class_name WorldCombat
extends Node
## Real-time combat in world-combat zones: the active trio (the first three living party members) vs wild mobs.
## You control one of them (`controlled`; `unit` and `avatar` are that one's).
## - EXPLORING: the trainer has control; the trio (CreatureAvatars) follows. Tab picks targets.
## - Possession: an ability key on a target, or a mob turning on the creature, hands control and the
##   camera to the creature (CameraRig blend). The trainer stands still and can't be attacked.
## - Combat starts on the first hit either way (battle_started); it ends when every engaged mob is dead or
##   nothing has been engaged for DISENGAGE_SECONDS, and control returns to the trainer.
## - Auto-attack swings whenever the target is in range and faced (FACING_HALF_ANGLE; the swing waits, it
##   doesn't reset). Abilities and orb throws check facing only when they start. 1-6 use the creature's moves
##   (CombatUnit: GCD, cooldowns, Focus, casts; moving cancels a cast).
## - Mobs fight whoever tops their threat (ThreatTable); CombatRules works out every hit, heal and effect.
## - Each kill pays tokens once and its full XP to every living creature of the trio (BattleRewards).
## - In a dungeon (and the F1 test trio) the team is party slots 1-3, locked: no reserves, and after a won fight the
##   fainted get up at DUNGEON_REVIVE_HP (apply_party_mode).
## - Otherwise a fainted creature stays down until the fight ends (then the next living party member takes its place);
##   control passes to a living one. With all of them down it is a defeat (GameManager.whiteout()), whatever is
##   left in reserve. The village is a safe zone.
## - Freezes while any menu holds the input lock (it never takes the lock itself).
## Emits the same game events as the turn-based battle so the tutorial keeps working.

signal target_changed(mob: WildMob)
signal unit_changed(unit: CombatUnit)
## Floating combat text request: world position, text, kind (Kind), crit.
signal floating_text(pos: Vector3, text: String, kind: int, crit: bool)
## A short error or info line for the HUD ("Out of range", "Not enough focus", ...).
signal notice(text: String)
## A hotbar ability was pressed: what it did.
signal ability_pressed(index: int, result: Press)
## A hotbar key reached the game but something swallowed it before the hotbar (`focus` = the focused control).
signal key_lost(index: int, focus: String)
signal possession_changed(possessed: bool)
## Orb throw cast started (item) or ended (null; `thrown` = it completed, whether or not it caught).
signal orb_cast_changed(orb: ItemData)
signal orb_result(mob: WildMob, caught: bool)

## Orbs T may use, cheapest first.
const ORB_ORDER: Array[StringName] = [&"basic_orb", &"great_orb", &"ultra_orb"]

enum State { EXPLORING, POSSESSED }

## Tests turn this off so scene tests that walk through Goldmeadow are not attacked by mobs.
static var enabled: bool = true
## How many creatures fight at once: 1 in the open world; 3 turns on companions, party frames and mid-fight swapping
## (dungeons, tests). Read when the node enters the tree; apply_party_mode() changes it from there.
static var party_size: int = CombatConfig.ACTIVE_PARTY_SIZE
const HOTBAR_ACTIONS: Array[StringName] = [&"hotbar_1", &"hotbar_2", &"hotbar_3", &"hotbar_4", &"hotbar_5", &"hotbar_6"]
## What pressing a hotbar ability did.
enum Press { FIRED, CAST, GCD, CASTING, COOLDOWN, FOCUS, RANGE, FACING, MOVING, LOCKED, NO_TARGET, UNSAFE, NO_CREATURE, EMPTY }
const PRESS_TEXT: Dictionary = {
	Press.GCD: "Can't cast that yet",
	Press.CASTING: "Can't cast that yet",
	Press.COOLDOWN: "Still on cooldown",
	Press.FOCUS: "Not enough focus",
	Press.RANGE: "Out of range",
	Press.FACING: "You must face your target",
	Press.MOVING: "Can't cast while moving",
	Press.NO_TARGET: "No target",
}
enum Kind { DAMAGE_OUT, DAMAGE_IN, MISS, INFO, REWARD, HEAL }

var state: State = State.EXPLORING
## True from the first hit until combat ends (Focus regen, events).
var in_combat: bool = false
var trainer: PlayerController = null
var rig: CameraRig = null
## The trio, by slot: bodies (always three, hidden when unused) and combat states (null when unused).
var avatars: Array[CreatureAvatar] = []
var units: Array[CombatUnit] = []
## Plays the creatures you don't control.
var companions: CompanionDriver = null
## The team is party slots 1-3 and nobody steps in for them.
var team_locked: bool = false
## party_size outside dungeons, restored when this node leaves the tree.
var _base_size: int = 1
var _resized: bool = false
## The running fight: mobs beaten, and whether one got away.
var _fight_kills: int = 0
var _fight_fled: bool = false
## The slot you control.
var controlled: int = 0
var avatar: CreatureAvatar:
	get:
		return avatars[controlled] if not avatars.is_empty() else null
var combat_text: CombatText = null
var ring: TargetRing = null
## The controlled creature's combat state (null when the whole party has fainted).
var unit: CombatUnit:
	get:
		return units[controlled] if not units.is_empty() else null
var target: WildMob = null
## Mobs currently fighting the trio.
var engaged: Array[WildMob] = []
## Seconds since combat ended (HP regen starts after HP_REGEN_DELAY).
var since_combat: float = 999.0
## The orb being thrown (null when no throw is in progress) and its remaining cast time.
var orb_item: ItemData = null
var orb_left: float = 0.0
var _orb_target: WildMob = null
var _idle_time: float = 0.0
## Seconds of play, and when each message was last shown.
var _clock: float = 0.0
var _said: Dictionary = {}
## A hotbar key that reached the game but not (yet) the hotbar; -1 = none.
var _key_waiting: int = -1
## Seconds until control may be swapped again.
var _swap_cd: float = 0.0
## By slot: what each creature's running ability is aimed at.
var _cast_mob: Array[WildMob] = [null, null, null]
var _cast_ally: Array[CombatUnit] = [null, null, null]
## Status tints (PaintedLook) are refreshed this often.
const TINT_SECONDS: float = 0.2
var _tint_check: float = 0.0
## Reused list for smart heals.
var _reach: Array[CombatUnit] = []


func _ready() -> void:
	add_to_group(&"world_combat")
	GameManager.input_lock_changed.connect(_on_input_lock_changed)
	GameManager.roster_changed.connect(_on_roster_changed)
	companions = CompanionDriver.new(self)
	_base_size = party_size
	units.resize(party_size)
	for i: int in party_size:
		_add_body()
	ring = TargetRing.new()
	ring.name = "TargetRing"
	add_child(ring)
	combat_text = CombatText.new()
	combat_text.name = "CombatText"
	add_child(combat_text)
	floating_text.connect(combat_text.show_text)
	target_changed.connect(ring.set_target)
	_setup.call_deferred()


func _exit_tree() -> void:
	if _resized:
		party_size = _base_size
	GameManager.team_locked = false


func _add_body() -> CreatureAvatar:
	var body := CreatureAvatar.new()
	body.slot = avatars.size()
	body.name = "CreatureAvatar" if body.slot == 0 else "CreatureAvatar%d" % (body.slot + 1)
	add_child(body)
	avatars.append(body)
	return body


## Three creatures and a locked team in a dungeon or with the F1 test trio, else the open world's size. `map` is the
## current map unless a test passes a stand-in.
func apply_party_mode(map: MapData = null) -> void:
	if map == null:
		map = MapManager.current()
	var locked: bool = GameManager.test_trio or (map != null and map.kind == MapData.Kind.DUNGEON)
	set_party_size(CombatConfig.MAX_ACTIVE_CREATURES if locked else _base_size, locked)


## Adds or removes bodies; a running fight ends first (its mobs give up).
func set_party_size(size: int, locked: bool) -> void:
	if state == State.POSSESSED:
		for mob: WildMob in engaged.duplicate():
			mob.force_evade()
		set_target(null)
		end_possession()
	_resized = true
	team_locked = locked
	GameManager.team_locked = locked
	party_size = size
	while avatars.size() < size:
		var body := _add_body()
		body.setup(trainer, rig)
	while avatars.size() > size:
		var body: CreatureAvatar = avatars.pop_back()
		body.set_creature(null)
		remove_child(body)
		body.queue_free()
	units.resize(size)
	controlled = 0
	if enabled:
		_refresh_trio()


func _setup() -> void:
	trainer = get_tree().get_first_node_in_group(&"player") as PlayerController
	if trainer == null:
		set_process(false)
		return
	rig = trainer.get_node_or_null(^"CameraRig") as CameraRig
	for body: CreatureAvatar in avatars:
		body.setup(trainer, rig)
	if not enabled:
		for body: CreatureAvatar in avatars:
			body.set_creature(null)
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	for node: Node in get_tree().get_nodes_in_group(&"wild_mob"):
		_watch_mob(node as WildMob)
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	if maps != null:
		maps.map_changed.connect(apply_party_mode)
	var map: MapData = MapManager.current()
	if GameManager.test_trio or (map != null and map.kind == MapData.Kind.DUNGEON):
		apply_party_mode(map)
	else:
		_refresh_trio()


func _watch_mob(mob: WildMob) -> void:
	if mob == null or mob.strike.is_connected(_on_mob_strike):
		return
	mob.strike.connect(_on_mob_strike)
	mob.aggroed.connect(_on_mob_aggroed)
	mob.evade_started.connect(_on_mob_evaded)
	mob.died.connect(_on_mob_left)


# --- The active trio ------------------------------------------------------------

## The active creature, or with a party size of 3 the first three living party members (with a locked team, party
## slots 1-3, a fainted one leaving its place empty), take the slots (outside
## combat only). A creature that stays keeps its
## CombatUnit, so Focus and cooldowns carry over.
func _refresh_trio() -> void:
	var old: Array[CombatUnit] = units.duplicate()
	var lead_before: CreatureInstance = units[0].inst if units[0] != null else null
	var filled: Array[bool] = []
	filled.resize(party_size)
	if party_size == 1:
		var active := GameManager.get_active()
		if active != null:
			_fill_slot(0, active, old)
			filled[0] = true
	else:
		var i: int = 0
		var party := GameManager.get_party()
		for n: int in party.size():
			if i >= party_size or (team_locked and n >= party_size):
				break
			if not party[n].is_fainted():
				var at: int = n if team_locked else i
				_fill_slot(at, party[n], old)
				filled[at] = true
				i += 1
	for empty: int in party_size:  # its body leaves "mob_target"; with none left nothing aggroes
		if not filled[empty]:
			units[empty] = null
			avatars[empty].set_creature(null)
	var lead_now: CreatureInstance = units[0].inst if units[0] != null else null
	if units[controlled] == null or lead_now != lead_before:
		controlled = 0
		for s: int in party_size:
			if units[s] != null:
				controlled = s
				break
	unit_changed.emit(unit)


func _fill_slot(i: int, inst: CreatureInstance, old: Array[CombatUnit]) -> void:
	var kept: CombatUnit = null
	for u: CombatUnit in old:
		if u != null and u.inst == inst and not u.is_dead():
			kept = u
	if kept == null:
		kept = CombatUnit.create_owned(inst)
	else:
		kept.sync_from_instance()
		kept.refresh_abilities()
	kept.slot = i
	units[i] = kept
	var body: CreatureAvatar = avatars[i]
	if body.creature != inst or body.mode == CreatureAvatar.Mode.DOWN:
		var fresh: bool = body.creature == null or body.mode == CreatureAvatar.Mode.DOWN
		body.set_creature(inst)
		if fresh:
			body.snap_to_trainer()


## Mid-fight the trio is fixed; a potion used from the party screen still counts for whoever is standing.
func _on_roster_changed() -> void:
	if not in_combat:
		_refresh_trio()
		return
	for u: CombatUnit in units:
		if is_up(u) and u.inst.current_hp > ceili(u.hp_ratio() * float(u.inst.get_max_hp())):
			u.sync_from_instance()


static func is_up(u: CombatUnit) -> bool:
	return u != null and not u.is_dead()


## How many of the trio can still fight.
func living_count() -> int:
	var n: int = 0
	for u: CombatUnit in units:
		n += 1 if is_up(u) else 0
	return n


## Z/X/C. In the open world: picks party slot `i` as the active creature, outside combat. With a bigger party size:
## takes control of slot `i`.
func pick_creature(i: int) -> bool:
	if party_size > 1:
		return set_control(i)
	var party := GameManager.get_party()
	if i < 0 or i >= party.size() or (unit != null and party[i] == unit.inst):
		return false
	if is_fighting():
		say("Not during combat")
		return false
	if party[i].is_fainted():
		say("%s has fainted" % party[i].get_display_name())
		return false
	cancel_orb()
	GameManager.set_active(party[i])
	notice.emit("Go, %s!" % party[i].get_display_name())
	return true


func is_fighting() -> bool:
	return in_combat or not engaged.is_empty()


## Takes control of slot `i` (the others are COMPANIONs during a fight). False when it can't. `forced`: the
## controlled creature fainted, so the cooldown doesn't apply. The creature you leave finishes its cast.
func set_control(i: int, forced: bool = false) -> bool:
	if i < 0 or i >= units.size() or i == controlled:
		return false
	if not is_up(units[i]):
		if units[i] != null:
			notice.emit("%s has fainted" % units[i].inst.get_display_name())
		return false
	if _swap_cd > 0.0 and not forced:
		return false
	_swap_cd = CombatConfig.SWAP_COOLDOWN
	cancel_orb()
	controlled = i
	if state == State.POSSESSED:
		_set_modes()
		rig.follow(avatar, CombatConfig.SWAP_BLEND)
	unit_changed.emit(unit)
	return true


func _set_modes() -> void:
	for i: int in avatars.size():
		if avatars[i].mode == CreatureAvatar.Mode.DOWN:
			continue
		if state != State.POSSESSED:
			avatars[i].mode = CreatureAvatar.Mode.FOLLOW
		elif i == controlled:
			avatars[i].mode = CreatureAvatar.Mode.CONTROLLED
		else:
			avatars[i].goal = avatars[i].global_position
			avatars[i].mode = CreatureAvatar.Mode.COMPANION


# --- Main loop ----------------------------------------------------------------------

## Guard / Burst / Renew tint the creatures that carry them (the trio and the mobs in the fight).
func _update_tints() -> void:
	for i: int in avatars.size():
		PaintedLook.set_status_tint(avatars[i].model(), PaintedLook.status_color(units[i] if i < units.size() else null))
	for mob: WildMob in engaged:
		if is_instance_valid(mob):
			PaintedLook.set_status_tint(mob.model(), PaintedLook.status_color(mob.unit))


func _process(delta: float) -> void:
	if trainer == null:
		return
	WildMob.damage_mult = CombatConfig.TUTORIAL_MOB_DAMAGE if GameManager.is_tutorial_active() else 1.0
	_clock += delta
	if _key_waiting >= 0:
		var holder: Control = get_viewport().gui_get_focus_owner()
		key_lost.emit(_key_waiting, String(holder.name) if holder != null else "nothing")
		_key_waiting = -1
	_swap_cd = maxf(0.0, _swap_cd - delta)
	for body: CreatureAvatar in avatars:
		PaintedLook.tick_flash(body.model(), delta)
	_tint_check -= delta
	if _tint_check <= 0.0:
		_tint_check = TINT_SECONDS
		_update_tints()
	if target != null and not target.is_hostile_target():
		set_target(null)
	if unit == null:
		return
	for u: CombatUnit in units:
		if is_up(u):
			_tick_unit(u, delta)
	if state == State.POSSESSED:
		_tick_orb(delta)
		_auto_attack()
		companions.tick(delta)
		_check_disengage(delta)
	if not in_combat:
		since_combat += delta
		if since_combat >= CombatConfig.HP_REGEN_DELAY:
			for u: CombatUnit in units:
				if is_up(u) and u.hp < u.max_hp:
					u.heal(u.max_hp * CombatConfig.HP_REGEN_PER_SEC * delta)


func _tick_unit(u: CombatUnit, delta: float) -> void:
	if state == State.POSSESSED and u.slot == controlled and u.is_casting() and avatar.input_dir != Vector2.ZERO:
		u.cancel_cast()
		notice.emit("Interrupted")
	var completed: int = u.tick(delta, in_combat)
	if u.renewed > 0.0 and u.renew_slot >= 0:
		_show_heal(units[u.renew_slot], u, u.renewed)
	if completed >= 0 and state == State.POSSESSED:
		_land_ability(u, u.moves[completed])


func _auto_attack() -> void:
	if target == null or not _in_range(target, CombatMath.attack_range(unit.inst)):
		return
	if not is_facing_target():
		return  # the swing timer waits at ready; it resumes the moment the target is faced again
	if not unit.is_dead() and unit.take_swing():
		avatar.play_attack()
		_resolve_hit(CombatMath.auto_move())


func _check_disengage(delta: float) -> void:
	var busy: bool = not engaged.is_empty() or (target != null and target.is_hostile_target())
	if busy:
		_idle_time = 0.0
		return
	_idle_time += delta
	if _idle_time >= CombatConfig.DISENGAGE_SECONDS or (in_combat and engaged.is_empty() and target == null):
		end_possession()


# --- Possession ---------------------------------------------------------------------

func begin_possession() -> bool:
	if state == State.POSSESSED:
		return true
	if unit == null:
		GameManager.toast("Your team is exhausted! Rest at the shrine.")
		return false
	if CombatConfig.is_safe(avatar.global_position) or CombatConfig.is_safe(trainer.global_position):
		notice.emit("You can't fight in the village.")
		return false
	state = State.POSSESSED
	_idle_time = 0.0
	trainer.controls_enabled = false
	trainer.velocity = Vector3.ZERO
	_set_modes()
	rig.follow(avatar, CombatConfig.CAMERA_BLEND)
	possession_changed.emit(true)
	return true


## Control goes back to the trainer (combat over, or defeat).
func end_possession() -> void:
	if state != State.POSSESSED:
		return
	state = State.EXPLORING
	in_combat = false
	since_combat = 0.0
	for u: CombatUnit in units:
		if u != null:
			u.cancel_cast()
	cancel_orb()
	trainer.controls_enabled = true
	_set_modes()
	rig.follow(trainer, CombatConfig.CAMERA_BLEND)
	engaged.clear()
	if team_locked and _fight_kills > 0 and not _fight_fled:
		_revive_fallen()
	_fight_kills = 0
	_fight_fled = false
	GameManager.save_game()
	possession_changed.emit(false)
	_refresh_trio()


## Locked team, after a won fight: the fainted of party slots 1-3 get up.
func _revive_fallen() -> void:
	var party := GameManager.get_party()
	for i: int in mini(party_size, party.size()):
		if party[i].is_fainted():
			party[i].current_hp = maxi(1, ceili(party[i].get_max_hp() * CombatConfig.DUNGEON_REVIVE_HP))
			notice.emit("%s got back up" % party[i].get_display_name())


func _start_combat(mob: WildMob) -> void:
	if not begin_possession():
		return
	if in_combat:
		return
	in_combat = true
	since_combat = 0.0
	GameManager.emit_event(&"battle_started", {"world": true, "wild_level": mob.get_instance().level, "allies": living_count()})


# --- Targeting --------------------------------------------------------------------------

func set_target(mob: WildMob) -> void:
	if mob == target:
		return
	if target != null and is_instance_valid(target):
		target.set_targeted(false)
	target = mob
	if mob != null:
		mob.set_targeted(true)
	if mob == null and unit != null and unit.is_casting() and unit.moves[unit.cast_index].needs_enemy():
		unit.cancel_cast()
	target_changed.emit(mob)


## Living, non-evading mobs within TARGET_RANGE in a cone in front of the camera, by angle then distance.
func target_candidates() -> Array[WildMob]:
	var from: Vector3 = _body().global_position
	var forward := Vector3.FORWARD.rotated(Vector3.UP, rig.yaw)
	var cos_limit: float = cos(deg_to_rad(CombatConfig.TARGET_HALF_ANGLE_DEG))
	var scored: Array = []
	for node: Node in get_tree().get_nodes_in_group(&"hostile"):
		var mob := node as WildMob
		if mob == null or not mob.is_hostile_target():
			continue
		var to := Vector3(mob.global_position.x - from.x, 0.0, mob.global_position.z - from.z)
		var dist: float = to.length()
		if dist > CombatConfig.TARGET_RANGE or dist < 0.001:
			continue
		var dot: float = forward.dot(to / dist)
		if dot < cos_limit:
			continue
		scored.append([-dot, dist, mob])
	scored.sort()
	var out: Array[WildMob] = []
	for entry: Array in scored:
		out.append(entry[2] as WildMob)
	return out


## Tab / Shift+Tab.
func cycle_target(backwards: bool = false) -> WildMob:
	var list := target_candidates()
	if list.is_empty():
		set_target(null)
		notice.emit("No targets")
		return null
	var i: int = list.find(target)
	if i < 0:
		i = list.size() - 1 if backwards else 0
	else:
		i = (i + (list.size() - 1 if backwards else 1)) % list.size()
	set_target(list[i])
	return list[i]


## Whether the creature faces the current target (false with no target).
func is_facing_target() -> bool:
	if target == null:
		return false
	return CombatMath.is_facing(avatar.global_position, avatar.forward(), target.global_position, CombatConfig.FACING_HALF_ANGLE)


func _body() -> Node3D:
	return avatar if state == State.POSSESSED else trainer


func _in_range(mob: WildMob, reach: float) -> bool:
	var a: Vector3 = avatar.global_position
	var b: Vector3 = mob.global_position
	return Vector2(a.x - b.x, a.z - b.z).length() <= reach


# --- Abilities ------------------------------------------------------------------------------

## Hotbar slot `index` (0-based). Possesses the creature if needed; returns true if the ability started.
## Presses hotbar ability `index`. True when it fired or its cast started; otherwise the reason is shown.
func use_ability(index: int) -> bool:
	var result: Press = _press(index)
	if PRESS_TEXT.has(result):
		say(String(PRESS_TEXT[result]))
	elif result == Press.LOCKED:
		say("Unlocks at level %d" % CreatureData.KIT_UNLOCK_LEVELS[index])
	ability_pressed.emit(index, result)
	return result == Press.FIRED or result == Press.CAST


## An instant fires right away and a cast-time ability starts its cast. Nothing is remembered for later: a press
## during the global cooldown or a cast does nothing but say so.
func _press(index: int) -> Press:
	if unit == null:
		GameManager.toast("Your team is exhausted! Rest at the shrine.")
		return Press.NO_CREATURE
	if index < 0 or index >= unit.moves.size():
		return Press.LOCKED if index >= 0 and unit.inst.get_locked_ability(index) != null else Press.EMPTY
	var move: MoveData = unit.moves[index]
	if move.needs_enemy() and (target == null or not target.is_hostile_target()):
		return Press.NO_TARGET
	var moving: bool = _is_moving()
	if not begin_possession():
		return Press.UNSAFE
	match unit.can_use(index):
		CombatUnit.Use.GCD:
			return Press.GCD
		CombatUnit.Use.CASTING:
			return Press.CASTING
		CombatUnit.Use.COOLDOWN:
			return Press.COOLDOWN
		CombatUnit.Use.DEAD:
			return Press.NO_CREATURE
	if move.needs_enemy():
		if not _in_range(target, CombatMath.ability_range(move, unit.inst)):
			return Press.RANGE
		if not is_facing_target():
			return Press.FACING
	if unit.can_use(index) == CombatUnit.Use.FOCUS:
		return Press.FOCUS
	var cast: bool = CombatMath.cast_time(move) > 0.0
	if cast and moving:
		return Press.MOVING
	cancel_orb()  # using an ability cancels a throw
	start_ability(unit, index, target, smart_ally(unit, move))
	return Press.CAST if cast else Press.FIRED


## You are steering the creature (or, before the fight, the trainer).
func _is_moving() -> bool:
	if state == State.POSSESSED:
		return avatar.input_dir != Vector2.ZERO
	return Vector2(trainer.velocity.x, trainer.velocity.z).length() > 0.5


## Shows a message on the HUD. The same message again within NOTICE_REPEAT seconds is skipped; another one never is.
func say(text: String) -> void:
	if _clock < float(_said.get(text, -INF)) + CombatConfig.NOTICE_REPEAT:
		return
	_said[text] = _clock
	notice.emit(text)


## Starts ability `index` of `u` (the caller checked can_use and range) at `mob` or `ally`; it lands now or when its
## cast completes.
func start_ability(u: CombatUnit, index: int, mob: WildMob, ally: CombatUnit) -> void:
	_cast_mob[u.slot] = mob
	_cast_ally[u.slot] = ally
	if u.begin(index):
		_land_ability(u, u.moves[index])


## Whom a friendly ability goes to: the caster for SELF, else the weakest living ally in range.
func smart_ally(u: CombatUnit, move: MoveData) -> CombatUnit:
	match move.target:
		MoveData.Target.SELF:
			return u
		MoveData.Target.ALLY:
			return CombatRules.weakest(allies_in_range(u, CombatMath.ability_range(move, u.inst)))
	return null


## Living creatures of the trio within `reach` of `u`, itself included. The list is reused by the next call.
func allies_in_range(u: CombatUnit, reach: float) -> Array[CombatUnit]:
	_reach.clear()
	for other: CombatUnit in units:
		if is_up(other) and _flat_dist(avatars[u.slot], avatars[other.slot]) <= reach:
			_reach.append(other)
	return _reach


static func _flat_dist(a: Node3D, b: Node3D) -> float:
	return Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()


# --- Orb throw ----------------------------------------------------------------------------------

## The cheapest orb the player owns (null when out of orbs).
static func cheapest_orb() -> ItemData:
	for id: StringName in ORB_ORDER:
		if GameManager.get_item_count(id) > 0:
			return CreatureDB.get_item(id)
	return null


## T: starts a 2.5 s throw at the target. No orb is used until the cast completes.
## T again during the throw cancels it (returns false).
func throw_orb() -> bool:
	if orb_item != null:
		cancel_orb("Throw cancelled")
		return false
	if unit == null:
		GameManager.toast("Your team is exhausted! Rest at the shrine.")
		return false
	if target == null or not target.is_alive():
		notice.emit("No target")
		return false
	if target.state == WildMob.State.EVADE:
		notice.emit("It's evading!")
		return false
	var orb := cheapest_orb()
	if orb == null:
		notice.emit("No orbs. Buy orbs from the merchant in town.")
		return false
	if not begin_possession():
		return false
	if not _in_range(target, CombatConfig.ORB_RANGE):
		notice.emit("Out of range")
		return false
	if not is_facing_target():
		say(String(PRESS_TEXT[Press.FACING]))
		return false
	unit.cancel_cast()
	orb_item = orb
	orb_left = CombatConfig.ORB_CAST
	_orb_target = target
	orb_cast_changed.emit(orb)
	return true


## Stops a throw in progress without using the orb.
func cancel_orb(reason: String = "") -> void:
	if orb_item == null:
		return
	orb_item = null
	orb_left = 0.0
	_orb_target = null
	if reason != "":
		notice.emit(reason)
	orb_cast_changed.emit(null)


func _tick_orb(delta: float) -> void:
	if orb_item == null:
		return
	if avatar.input_dir != Vector2.ZERO:
		cancel_orb("Interrupted")
		return
	if _orb_target != target or not _orb_target.is_alive():
		cancel_orb()
		return
	if _orb_target.state == WildMob.State.EVADE:
		cancel_orb("It's evading!")
		return
	if not _in_range(_orb_target, CombatConfig.ORB_RANGE):
		cancel_orb("Out of range")
		return
	orb_left -= delta
	if orb_left <= 0.0:
		_finish_orb()


func _finish_orb() -> void:
	var orb: ItemData = orb_item
	var mob: WildMob = _orb_target
	orb_item = null
	orb_left = 0.0
	_orb_target = null
	orb_cast_changed.emit(null)
	if not GameManager.use_item(orb.id):
		notice.emit("No orbs. Buy orbs from the merchant in town.")
		return
	var wild: CreatureInstance = mob.get_instance()
	var chance: float = BattleState.catch_chance_for(wild.data.catch_rate, mob.unit.hp_ratio(), orb.power)
	var at: Vector3 = mob.global_position + Vector3.UP * 2.0
	_start_combat(mob)
	if randf() >= chance:
		mob.shake()
		mob.pull(avatar)
		if not engaged.has(mob) and mob.is_alive():
			engaged.append(mob)
		floating_text.emit(at, "Broke free!", Kind.INFO, false)
		orb_result.emit(mob, false)
		return
	var lines: Array[String] = []
	var result := BattleRewards.capture(wild, _participants(), lines)
	var caught := _mob_event(mob)  # before the release: its camp is known only while it lives
	caught["species"] = wild.data.id  # older listeners
	engaged.erase(mob)
	if target == mob:
		set_target(null)
	_release_mob(mob)
	var said: String = "Gotcha! %s" % wild.data.display_name
	if result.raised_to > 0:
		said += " - yours is now Lv %d" % result.raised_to
	floating_text.emit(at, said, Kind.REWARD, false)
	_show_xp(result.xp)
	GameManager.emit_event(&"creature_caught", caught)
	_report_level_ups(result)
	orb_result.emit(mob, true)
	GameManager.save_game()


## A caught mob leaves the world now; its spawner slot starts the respawn timer.
func _release_mob(mob: WildMob) -> void:
	var spawner := mob.get_parent() as MobSpawner
	if spawner != null:
		spawner.release(mob)
	else:
		mob.remove()


func _land_ability(u: CombatUnit, move: MoveData) -> void:
	var body: CreatureAvatar = avatars[u.slot]
	if not move.needs_enemy():
		var ally: CombatUnit = _cast_ally[u.slot]
		if not is_up(ally) or _flat_dist(body, avatars[ally.slot]) > CombatMath.ability_range(move, u.inst) + 1.0:
			ally = smart_ally(u, move)
		body.play_cast()
		_show_heal(u, ally, CombatRules.apply_friendly(u, ally, move))
		return
	var mob: WildMob = _cast_mob[u.slot]
	if mob == null or not mob.is_hostile_target():
		return
	if _flat_dist(body, mob) > CombatMath.ability_range(move, u.inst) + 1.0:
		if u.slot == controlled:
			notice.emit("Out of range")
		return
	body.play_attack()
	if move.kind == MoveData.Kind.TAUNT:
		mob.pull(body)
		_engage(mob)
		mob.threat.taunt(u.slot, move.duration, move.threat_bonus)
		mob.retarget()
		floating_text.emit(mob.global_position + Vector3.UP * 1.6, "Taunted", Kind.INFO, false)
		return
	_resolve_hit(move, u, mob)


## Shows `healed` HP on `to` and gives the healer its threat on every engaged mob.
func _show_heal(healer: CombatUnit, to: CombatUnit, healed: float) -> void:
	if healed <= 0.0 or healer == null:
		return
	floating_text.emit(avatars[to.slot].global_position + Vector3.UP * 1.5, "+%d" % ceili(healed / CombatConfig.HP_SCALE), Kind.HEAL, false)
	if is_up(healer):
		for mob: WildMob in engaged:
			mob.threat.add(healer.slot, CombatRules.heal_threat(healer, healed, engaged.size()))


## One hit of `u` (the controlled creature by default) on `mob` (the current target by default).
func _resolve_hit(move: MoveData, u: CombatUnit = null, mob: WildMob = null) -> void:
	if u == null:
		u = unit
	if mob == null:
		mob = target
	var body: CreatureAvatar = avatars[u.slot]
	var hit := CombatRules.roll_damage(u, mob.unit, move)
	var at: Vector3 = mob.global_position + Vector3.UP * 1.6
	if not hit.hit:
		floating_text.emit(at, "Miss", Kind.MISS, false)
		_start_combat(mob)
		mob.pull(body)
		return
	if not mob.take_hit(hit.amount, body):
		floating_text.emit(at, "Evade", Kind.MISS, false)
		return
	if mob.is_alive():
		mob.threat.add(u.slot, CombatRules.damage_threat(u, hit.amount, move))
	floating_text.emit(at, str(ceili(hit.amount / CombatConfig.HP_SCALE)), Kind.DAMAGE_OUT, hit.crit)
	_engage(mob)
	if not mob.is_alive():
		_on_mob_killed(mob)


func _engage(mob: WildMob) -> void:
	_start_combat(mob)
	if not engaged.has(mob) and mob.is_alive():
		engaged.append(mob)


## Everyone of the trio still standing: they get the XP.
func _participants() -> Array[CreatureInstance]:
	var out: Array[CreatureInstance] = []
	for u: CombatUnit in units:
		if is_up(u):
			out.append(u.inst)
	return out


func _on_mob_killed(mob: WildMob) -> void:
	_fight_kills += 1
	engaged.erase(mob)
	if target == mob:
		set_target(null)
	var lines: Array[String] = []
	var result := BattleRewards.win(mob.get_instance(), _participants(), lines)
	var at: Vector3 = mob.global_position + Vector3.UP * 2.0
	floating_text.emit(at, "+%d tokens" % result.tokens, Kind.REWARD, false)
	_show_xp(result.xp)
	var event := _mob_event(mob)
	var quests := get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	if quests != null:
		for item: ItemData in quests.roll_drops(event):
			at += Vector3.UP * 0.5
			floating_text.emit(at, "+1 %s" % item.display_name, Kind.REWARD, false)
	GameManager.emit_event(&"battle_won", event)
	_report_level_ups(result)
	GameManager.save_game()


## What quests need to know about a mob that was beaten or caught.
func _mob_event(mob: WildMob) -> Dictionary:
	var spawner := mob.get_parent() as MobSpawner
	var camp: SpawnCamp = spawner.camp_of(mob) if spawner != null else null
	var area := CreatureDB.area_at(mob.global_position)
	return {"world": true, "species_id": mob.get_instance().data.id, "level": mob.get_instance().level,
		"area_id": area.id if area != null else &"", "camp_id": camp.id if camp != null else &""}


func _show_xp(xp: int) -> void:
	for u: CombatUnit in units:
		if is_up(u):
			floating_text.emit(avatars[u.slot].global_position + Vector3.UP * 1.8, "+%d XP" % xp, Kind.REWARD, false)


func _report_level_ups(result: BattleRewards.Result) -> void:
	if result.level_ups.is_empty():
		return
	for up: Dictionary in result.level_ups:
		GameManager.emit_event(&"level_up", up)
		notice.emit("%s grew to Lv %d!" % [up["name"], up["new_level"]])
	refresh_after_level_up()


## Max HP, abilities and mob level colours after a level-up (a fight, or a quest turned in).
func refresh_after_level_up() -> void:
	for u: CombatUnit in units:
		if not is_up(u):
			continue
		u.refresh_max_hp()
		for move: MoveData in u.refresh_abilities():
			notice.emit("%s learned %s!" % [u.inst.get_display_name(), move.display_name])
	for node: Node in get_tree().get_nodes_in_group(&"wild_mob"):
		(node as WildMob).refresh_nameplate()
	unit_changed.emit(unit)


# --- Mob events -------------------------------------------------------------------------------

func _on_mob_aggroed(mob: WildMob) -> void:
	if mob.target_slot() < 0:
		return
	if not engaged.has(mob):
		engaged.append(mob)
	if state == State.EXPLORING:
		begin_possession()
	_pull_friends(mob)


## A pack comes whole. Social aggro: a mob's pair partner joins when it is near, up to party size + 1 engaged mobs
## (off during the tutorial).
func _pull_friends(mob: WildMob) -> void:
	for member: WildMob in mob.pack.duplicate():
		if member != mob and not member.is_engaged() and member.is_hostile_target():
			member.pull(mob.target)
	var friend: WildMob = mob.partner
	if friend == null or not WildMob.aggro_enabled or GameManager.is_tutorial_active() or engaged.size() > party_size:
		return
	if friend.is_engaged() or not friend.is_hostile_target() or CombatConfig.is_safe(friend.global_position):
		return
	if _flat_dist(friend, mob) <= CombatConfig.SOCIAL_AGGRO_RADIUS:
		friend.pull(mob.target)


func _on_mob_left(mob: WildMob) -> void:
	engaged.erase(mob)


func _on_mob_evaded(mob: WildMob) -> void:
	if engaged.has(mob):
		_fight_fled = true
	_on_mob_left(mob)


func _on_mob_strike(mob: WildMob, move: MoveData) -> void:
	var slot: int = mob.target_slot()
	if slot < 0 or not is_up(units[slot]):
		return
	if state == State.EXPLORING and not begin_possession():
		mob.force_evade()
		return
	_engage(mob)
	if target == null:
		set_target(mob)
	var victim: CombatUnit = units[slot]
	var hit := CombatRules.roll_damage(mob.unit, victim, move, WildMob.damage_mult)
	var at: Vector3 = avatars[slot].global_position + Vector3.UP * 1.5
	if not hit.hit:
		floating_text.emit(at, "Miss", Kind.MISS, false)
		return
	victim.take_damage(hit.amount)
	PaintedLook.hit_flash(avatars[slot].model())
	floating_text.emit(at, str(ceili(hit.amount / CombatConfig.HP_SCALE)), Kind.DAMAGE_IN, hit.crit)
	if victim.is_dead():
		_on_fainted(victim)


## A creature of the trio fainted: it stays down, its mobs turn on the others, and control passes on if it was yours.
func _on_fainted(victim: CombatUnit) -> void:
	victim.cancel_cast()
	GameManager.emit_event(&"creature_fainted", {"name": victim.inst.get_display_name()})
	if party_size == 1 and GameManager.get_active() != null:
		_step_in(GameManager.get_active())
		return
	avatars[victim.slot].fall()
	if living_count() == 0:
		_defeat()
		return
	for mob: WildMob in engaged:
		mob.threat.drop(victim.slot)
		mob.retarget()
	if victim.slot != controlled:
		notice.emit("%s fainted!" % victim.inst.get_display_name())
		return
	for step: int in range(1, units.size()):
		var i: int = (victim.slot + step) % units.size()
		if set_control(i, true):
			notice.emit("Go, %s!" % unit.inst.get_display_name())
			return


## The next living party member takes the fallen one's place on the same spot, in the same fight.
func _step_in(next: CreatureInstance) -> void:
	cancel_orb()
	GameManager.set_active(next)
	var old: Array[CombatUnit] = []
	_fill_slot(0, next, old)
	for mob: WildMob in engaged:
		mob.threat.drop(0)
		mob.threat.add(0, CombatConfig.AGGRO_THREAT)
	for node: Node in get_tree().get_nodes_in_group(&"wild_mob"):
		(node as WildMob).refresh_nameplate()
	notice.emit("Go, %s!" % next.get_display_name())
	unit_changed.emit(unit)


func _defeat() -> void:
	for mob: WildMob in engaged.duplicate():
		mob.force_evade()
	set_target(null)
	controlled = 0
	end_possession()
	GameManager.whiteout()
	GameManager.set_active(null)  # slot 1 leads again
	GameManager.save_game()
	_refresh_trio()


# --- Input ------------------------------------------------------------------------------------

## Tab is taken here, before the GUI's focus navigation can use it.
func _input(event: InputEvent) -> void:
	if GameManager.is_input_locked or trainer == null:
		return
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		for i: int in 6:
			if event.is_action_pressed(HOTBAR_ACTIONS[i]):
				_key_waiting = i  # _unhandled_input clears it; if something swallowed the key, the press log says what
	if event.is_action_pressed(&"target_next") and not event.is_echo():
		var key := event as InputEventKey
		cycle_target(key != null and key.shift_pressed)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_input_locked or trainer == null or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed(&"ui_cancel") and target != null:
		set_target(null)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"throw_orb"):
		throw_orb()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key != null and not key.is_command_or_control_pressed() and not key.ctrl_pressed:  # Cmd+C is not a swap
		for i: int in CombatConfig.MAX_ACTIVE_CREATURES:
			if event.is_action_pressed(StringName("control_%d" % (i + 1))):
				pick_creature(i)
				get_viewport().set_input_as_handled()
				return
	for i: int in 6:
		if event.is_action_pressed(HOTBAR_ACTIONS[i]):
			_key_waiting = -1
			use_ability(i)
			get_viewport().set_input_as_handled()
			return


func _on_input_lock_changed(is_locked: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if is_locked else Node.PROCESS_MODE_INHERIT
