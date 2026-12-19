class_name WorldCombat
extends Node
## Real-time combat in world-combat zones (slice 1: one controlled creature vs wild mobs).
## - EXPLORING: the trainer has control; the lead creature (CreatureAvatar) follows. Tab picks targets.
## - Possession: an ability key on a target, or a mob turning on the creature, hands control and the
##   camera to the creature (CameraRig blend). The trainer stands still and can't be attacked.
## - Combat starts on the first hit either way (battle_started); it ends when every engaged mob is dead or
##   nothing has been engaged for DISENGAGE_SECONDS, and control returns to the trainer.
## - Auto-attack swings whenever the target is in range and faced (FACING_HALF_ANGLE; the swing waits, it
##   doesn't reset). Abilities and orb throws check facing only when they start. 1-6 use the creature's moves
##   (CombatUnit: GCD, cooldowns, Focus, casts; moving cancels a cast).
## - Kills pay through BattleRewards (tokens, XP); a fainted creature swaps to the next living party member;
##   with none left it is a defeat (GameManager.whiteout()). The village is a safe zone.
## - Freezes while any menu holds the input lock (it never takes the lock itself).
## Emits the same game events as the turn-based battle so the tutorial keeps working.

signal target_changed(mob: WildMob)
signal unit_changed(unit: CombatUnit)
## Floating combat text request: world position, text, kind (Kind), crit.
signal floating_text(pos: Vector3, text: String, kind: int, crit: bool)
## A short error or info line for the HUD ("Out of range", "Not enough focus", ...).
signal notice(text: String)
signal possession_changed(possessed: bool)
## Orb throw cast started (item) or ended (null; `thrown` = it completed, whether or not it caught).
signal orb_cast_changed(orb: ItemData)
signal orb_result(mob: WildMob, caught: bool)

## Orbs T may use, cheapest first.
const ORB_ORDER: Array[StringName] = [&"basic_orb", &"great_orb", &"ultra_orb"]

enum State { EXPLORING, POSSESSED }

## Tests turn this off so scene tests that walk through Goldmeadow are not attacked by mobs.
static var enabled: bool = true
enum Kind { DAMAGE_OUT, DAMAGE_IN, MISS, INFO, REWARD }

var state: State = State.EXPLORING
## True from the first hit until combat ends (Focus regen, events).
var in_combat: bool = false
var trainer: PlayerController = null
var rig: CameraRig = null
var avatar: CreatureAvatar = null
var combat_text: CombatText = null
var ring: TargetRing = null
## The lead creature's combat state (null when the whole party has fainted).
var unit: CombatUnit = null
var target: WildMob = null
## Mobs currently fighting the creature.
var engaged: Array[WildMob] = []
## Seconds since combat ended (HP regen starts after HP_REGEN_DELAY).
var since_combat: float = 999.0
## The orb being thrown (null when no throw is in progress) and its remaining cast time.
var orb_item: ItemData = null
var orb_left: float = 0.0
var _orb_target: WildMob = null
var _idle_time: float = 0.0
var _facing_notice_cd: float = 0.0


func _ready() -> void:
	add_to_group(&"world_combat")
	GameManager.input_lock_changed.connect(_on_input_lock_changed)
	GameManager.roster_changed.connect(_on_roster_changed)
	avatar = CreatureAvatar.new()
	avatar.name = "CreatureAvatar"
	add_child(avatar)
	ring = TargetRing.new()
	ring.name = "TargetRing"
	add_child(ring)
	combat_text = CombatText.new()
	combat_text.name = "CombatText"
	add_child(combat_text)
	floating_text.connect(combat_text.show_text)
	target_changed.connect(ring.set_target)
	_setup.call_deferred()


func _setup() -> void:
	trainer = get_tree().get_first_node_in_group(&"player") as PlayerController
	if trainer == null:
		set_process(false)
		return
	rig = trainer.get_node_or_null(^"CameraRig") as CameraRig
	avatar.setup(trainer, rig)
	if not enabled:
		avatar.set_creature(null)
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	for node: Node in get_tree().get_nodes_in_group(&"wild_mob"):
		_watch_mob(node as WildMob)
	_refresh_lead()


func _watch_mob(mob: WildMob) -> void:
	if mob == null or mob.strike.is_connected(_on_mob_strike):
		return
	mob.strike.connect(_on_mob_strike)
	mob.aggroed.connect(_on_mob_aggroed)
	mob.evade_started.connect(_on_mob_left)
	mob.died.connect(_on_mob_left)


# --- Lead creature --------------------------------------------------------------

## The first living party member becomes the avatar (outside combat; inside it, see _on_lead_fainted).
func _refresh_lead() -> void:
	var lead: CreatureInstance = null
	for inst: CreatureInstance in GameManager.get_party():
		if not inst.is_fainted():
			lead = inst
			break
	if lead == null:  # the avatar leaves "mob_target", so nothing aggroes
		unit = null
		avatar.set_creature(null)
		unit_changed.emit(null)
		return
	if unit == null or unit.inst != lead:
		unit = CombatUnit.create(lead, CombatConfig.PLAYER_DAMAGE_SCALE)
		avatar.set_creature(lead)
		unit_changed.emit(unit)
	else:
		unit.sync_from_instance()


func _on_roster_changed() -> void:
	if not in_combat:
		_refresh_lead()


# --- Main loop ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if trainer == null:
		return
	WildMob.damage_mult = CombatConfig.TUTORIAL_MOB_DAMAGE if GameManager.is_tutorial_active() else 1.0
	_facing_notice_cd = maxf(0.0, _facing_notice_cd - delta)
	if target != null and not target.is_hostile_target():
		set_target(null)
	if unit == null:
		return
	var completed: int = unit.tick(delta, in_combat)
	if state == State.POSSESSED:
		if unit.is_casting() and avatar.input_dir != Vector2.ZERO:
			unit.cancel_cast()
			notice.emit("Interrupted")
		if completed >= 0:
			_land_ability(unit.moves[completed])
		_tick_orb(delta)
		_auto_attack()
		_check_disengage(delta)
	if not in_combat:
		since_combat += delta
		if since_combat >= CombatConfig.HP_REGEN_DELAY and not unit.is_dead() and unit.hp < unit.max_hp:
			unit.heal(unit.max_hp * CombatConfig.HP_REGEN_PER_SEC * delta)


func _auto_attack() -> void:
	if target == null or not _in_range(target, CombatMath.attack_range(unit.inst)):
		return
	if not is_facing_target():
		return  # the swing timer waits at ready; it resumes the moment the target is faced again
	if unit.take_swing():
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
	avatar.mode = CreatureAvatar.Mode.CONTROLLED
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
	if unit != null:
		unit.cancel_cast()
	cancel_orb()
	trainer.controls_enabled = true
	avatar.mode = CreatureAvatar.Mode.FOLLOW
	rig.follow(trainer, CombatConfig.CAMERA_BLEND)
	engaged.clear()
	GameManager.save_game()
	possession_changed.emit(false)
	_refresh_lead()


func _start_combat(mob: WildMob) -> void:
	if not begin_possession():
		return
	if in_combat:
		return
	in_combat = true
	since_combat = 0.0
	GameManager.emit_event(&"battle_started", {"world": true, "wild_level": mob.get_instance().level})


# --- Targeting --------------------------------------------------------------------------

func set_target(mob: WildMob) -> void:
	if mob == target:
		return
	if target != null and is_instance_valid(target):
		target.set_targeted(false)
	target = mob
	if mob != null:
		mob.set_targeted(true)
	if unit != null and unit.is_casting() and mob == null:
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


func _facing_notice() -> void:
	if _facing_notice_cd > 0.0:
		return
	_facing_notice_cd = CombatConfig.FACING_NOTICE_COOLDOWN
	notice.emit("You must face your target")


func _body() -> Node3D:
	return avatar if state == State.POSSESSED else trainer


func _in_range(mob: WildMob, reach: float) -> bool:
	var a: Vector3 = avatar.global_position
	var b: Vector3 = mob.global_position
	return Vector2(a.x - b.x, a.z - b.z).length() <= reach


# --- Abilities ------------------------------------------------------------------------------

## Hotbar slot `index` (0-based). Possesses the creature if needed; returns true if the ability started.
func use_ability(index: int) -> bool:
	if unit == null:
		GameManager.toast("Your team is exhausted! Rest at the shrine.")
		return false
	if index < 0 or index >= unit.moves.size():
		return false
	if target == null or not target.is_hostile_target():
		notice.emit("No target")
		return false
	if not begin_possession():
		return false
	var move: MoveData = unit.moves[index]
	if not _in_range(target, CombatMath.ability_range(move, unit.inst)):
		notice.emit("Out of range")
		return false
	if not is_facing_target():
		_facing_notice()
		return false
	match unit.can_use(index):
		CombatUnit.Use.GCD, CombatUnit.Use.CASTING:
			return false
		CombatUnit.Use.COOLDOWN:
			notice.emit("Not ready yet")
			return false
		CombatUnit.Use.FOCUS:
			notice.emit("Not enough focus")
			return false
		CombatUnit.Use.DEAD:
			return false
	cancel_orb()  # using an ability cancels a throw
	if unit.begin(index):
		_land_ability(move)
	return true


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
		_facing_notice()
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
	var participants: Array[CreatureInstance] = [unit.inst]
	var result := BattleRewards.capture(wild, participants, lines)
	engaged.erase(mob)
	if target == mob:
		set_target(null)
	_release_mob(mob)
	floating_text.emit(at, "Gotcha! %s" % wild.data.display_name, Kind.REWARD, false)
	floating_text.emit(avatar.global_position + Vector3.UP * 1.8, "+%d XP" % result.xp, Kind.REWARD, false)
	GameManager.emit_event(&"creature_caught", {"world": true, "species": wild.data.id})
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


func _land_ability(move: MoveData) -> void:
	if target == null or not target.is_hostile_target():
		return
	if not _in_range(target, CombatMath.ability_range(move, unit.inst) + 1.0):
		notice.emit("Out of range")
		return
	avatar.play_attack()
	_resolve_hit(move)


func _resolve_hit(move: MoveData) -> void:
	var mob: WildMob = target
	var hit := CombatMath.roll(unit.inst, mob.get_instance(), move, unit.damage_scale)
	var at: Vector3 = mob.global_position + Vector3.UP * 1.6
	if not hit.hit:
		floating_text.emit(at, "Miss", Kind.MISS, false)
		_start_combat(mob)
		mob.pull(avatar)
		return
	if not mob.take_hit(float(hit.amount), avatar):
		floating_text.emit(at, "Evade", Kind.MISS, false)
		return
	floating_text.emit(at, str(ceili(float(hit.amount) / CombatConfig.HP_SCALE)), Kind.DAMAGE_OUT, hit.crit)
	_start_combat(mob)
	if not engaged.has(mob) and mob.is_alive():
		engaged.append(mob)
	if not mob.is_alive():
		_on_mob_killed(mob)


func _on_mob_killed(mob: WildMob) -> void:
	engaged.erase(mob)
	if target == mob:
		set_target(null)
	var lines: Array[String] = []
	var participants: Array[CreatureInstance] = [unit.inst]
	var result := BattleRewards.win(mob.get_instance(), participants, lines)
	var at: Vector3 = mob.global_position + Vector3.UP * 2.0
	floating_text.emit(at, "+%d tokens" % result.tokens, Kind.REWARD, false)
	floating_text.emit(avatar.global_position + Vector3.UP * 1.8, "+%d XP" % result.xp, Kind.REWARD, false)
	GameManager.emit_event(&"battle_won", {"world": true})
	_report_level_ups(result)
	GameManager.save_game()


func _report_level_ups(result: BattleRewards.Result) -> void:
	for up: Dictionary in result.level_ups:
		unit.refresh_max_hp()
		GameManager.emit_event(&"level_up", up)
		notice.emit("%s grew to Lv %d!" % [up["name"], up["new_level"]])
	if not result.level_ups.is_empty():
		for node: Node in get_tree().get_nodes_in_group(&"wild_mob"):
			(node as WildMob).refresh_nameplate()
		unit_changed.emit(unit)


# --- Mob events -------------------------------------------------------------------------------

func _on_mob_aggroed(mob: WildMob) -> void:
	if mob.target != avatar:
		return
	if not engaged.has(mob):
		engaged.append(mob)
	if state == State.EXPLORING:
		begin_possession()


func _on_mob_left(mob: WildMob) -> void:
	engaged.erase(mob)


func _on_mob_strike(mob: WildMob, move: MoveData) -> void:
	if unit == null or unit.is_dead() or mob.target != avatar:
		return
	if state == State.EXPLORING and not begin_possession():
		mob.force_evade()
		return
	_start_combat(mob)
	if not engaged.has(mob):
		engaged.append(mob)
	if target == null:
		set_target(mob)
	var hit := CombatMath.roll(mob.get_instance(), unit.inst, move, mob.unit.damage_scale * WildMob.damage_mult)
	var at: Vector3 = avatar.global_position + Vector3.UP * 1.5
	if not hit.hit:
		floating_text.emit(at, "Miss", Kind.MISS, false)
		return
	unit.take_damage(float(hit.amount))
	floating_text.emit(at, str(ceili(float(hit.amount) / CombatConfig.HP_SCALE)), Kind.DAMAGE_IN, hit.crit)
	if unit.is_dead():
		_on_lead_fainted()


## The controlled creature fainted: swap in the next living party member, or lose.
func _on_lead_fainted() -> void:
	GameManager.emit_event(&"creature_fainted", {"name": unit.inst.get_display_name()})
	var next: CreatureInstance = null
	for inst: CreatureInstance in GameManager.get_party():
		if not inst.is_fainted():
			next = inst
			break
	if next != null:
		unit = CombatUnit.create(next, CombatConfig.PLAYER_DAMAGE_SCALE)
		avatar.set_creature(next)
		unit_changed.emit(unit)
		notice.emit("Go, %s!" % next.get_display_name())
		return
	_defeat()


func _defeat() -> void:
	for mob: WildMob in engaged.duplicate():
		mob.force_evade()
	set_target(null)
	end_possession()
	GameManager.whiteout()
	GameManager.save_game()
	_refresh_lead()


# --- Input ------------------------------------------------------------------------------------

## Tab is taken here, before the GUI's focus navigation can use it.
func _input(event: InputEvent) -> void:
	if GameManager.is_input_locked or trainer == null:
		return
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
	for i: int in 6:
		if event.is_action_pressed(StringName("hotbar_%d" % (i + 1))):
			use_ability(i)
			get_viewport().set_input_as_handled()
			return


func _on_input_lock_changed(is_locked: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if is_locked else Node.PROCESS_MODE_INHERIT
