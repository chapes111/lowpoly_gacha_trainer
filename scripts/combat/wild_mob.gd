class_name WildMob
extends CharacterBody3D
## A wild creature roaming a world-combat zone. Built from CreatureInstance.create at a level; pooled and
## reused by MobSpawner. AI decides at CombatConfig.AI_TICK (10 Hz, staggered per mob); it only moves
## every physics frame while walking or running. No navmesh: straight lines over the ground.
## Far from the player idle mobs sleep (CombatConfig.MOB_SLEEP_DISTANCE).
## States: IDLE / WANDER (around the middle of its spawn camp) -> CHASE (something in group "mob_target"
## within the aggro radius, outside the village) -> ATTACK (in range: auto swing + one of its first two
## moves every MOB_ABILITY_INTERVAL) -> EVADE (beyond the leash, target in the village, target gone or
## stuck: invulnerable, runs home, full heal) and DEAD (corpse, then back to the pool).
## Among the player's creatures it attacks whoever tops its ThreatTable (10% margin, Taunt); it evades when none is
## left to fight.
## Damage is applied by whoever listens: `strike` asks the listener to resolve a hit on `target`, and
## take_hit() is how the mob is damaged. Placeholder: a capsule tinted with the species colour; the
## species model_scene (CreatureModel) replaces it when present.

signal aggroed(mob: WildMob)
signal strike(mob: WildMob, move: MoveData)
signal died(mob: WildMob)
signal evade_started(mob: WildMob)
signal evaded(mob: WildMob)

enum State { IDLE, WANDER, CHASE, ATTACK, EVADE, DEAD, POOLED }

## Body capsule radius (the target ring is sized from it).
const COLLISION_RADIUS: float = 0.45

## False while nothing may be aggroed (e.g. the whole team has fainted).
static var aggro_enabled: bool = true
## Longest side of a wild mob's model at model_scale 1 (CreatureData.model_scale scales it).
const FIT_SIZE: float = 1.3
## A creature's nameplate text stays between these shares of the screen's height (about 14-26 px at 1080p).
const NAMEPLATE_MAX_SCREEN: float = 0.024
const NAMEPLATE_MIN_SCREEN: float = 0.013
## No mob aggroes on its own before this time (Time.get_ticks_msec): the grace after loading a save.
static var grace_until_msec: int = 0
## Mob damage multiplier on top of MOB_DAMAGE_SCALE (the tutorial lowers it).
static var damage_mult: float = 1.0

var state: State = State.POOLED
var unit: CombatUnit = null
var home: Vector3 = Vector3.ZERO
## It wanders within `wander_radius` of here (the middle of its camp).
var wander_center: Vector3 = Vector3.ZERO
var wander_radius: float = 0.0
var asleep: bool = false
## Physics ticks to stand still after spawning. For one step after a long jump a body's collision box spans the whole
## jump, and moving it then tests hundreds of metres of terrain (25-65 ms).
var _settle: int = 0
var target: Node3D = null
## Seconds left in the current state's timer (idle pause, corpse).
var state_time: float = 0.0
var ability_timer: float = 0.0

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
var _tick_acc: float = 0.0
var _move_to: Vector3 = Vector3.ZERO
var _moving: bool = false
var _speed: float = 0.0
var _best_dist: float = INF
var _stuck: float = 0.0
var _species: CreatureData = null
var _pivot: Node3D
var _placeholder: MeshInstance3D
var _placeholder_mat: StandardMaterial3D
var _model: Node3D = null
var _anim: AnimationPlayer = null
var _anim_clip: StringName = &""
var _nameplate: Label3D
var _shake: float = 0.0
## Where nearby mobs push this one (0..1 long, flat), refreshed on each AI tick.
var _push: Vector3 = Vector3.ZERO
## The overhead HP bar (under the nameplate) and the HP it last showed.
var bar: OverheadBar
var targeted: bool = false
## The other mob of its pair, if any: it joins the fight when this one does.
var partner: WildMob = null
## The mobs of its pack, itself included (empty = none): pull one and all of them come.
var pack: Array[WildMob] = []
## Threat of each creature of the active trio, by slot.
var threat := ThreatTable.new()
## Several living mobs are close by: most plates are hidden (CombatConfig.CROWD_*).
var crowded: bool = false
var _bar_hp: float = -1.0


func _ready() -> void:
	collision_layer = 64  # layer 7 "mob"
	collision_mask = 1    # world only: mobs never push the trainer or the creature
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = COLLISION_RADIUS
	capsule.height = 1.2
	shape.shape = capsule
	shape.position.y = 0.6
	add_child(shape)
	_pivot = Node3D.new()
	_pivot.name = "ModelPivot"
	add_child(_pivot)
	_placeholder = MeshInstance3D.new()
	_placeholder.name = "Placeholder"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.45
	mesh.height = 1.2
	_placeholder.mesh = mesh
	_placeholder.position.y = 0.6
	_placeholder_mat = StandardMaterial3D.new()
	_placeholder.material_override = _placeholder_mat
	_pivot.add_child(_placeholder)
	_nameplate = make_nameplate()
	add_child(_nameplate)
	bar = OverheadBar.new()
	bar.name = "HealthBar"
	bar.position.y = 1.9
	add_child(bar)
	add_to_group(&"wild_mob")
	_set_pooled(true)


static func make_nameplate() -> Label3D:
	var label := NameplateLabel.new()  # world-sized, limited on screen: no giant names up close
	label.name = "Nameplate"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.006
	label.near_distance = 0.0
	label.far_distance = 1.0e9
	label.max_screen = NAMEPLATE_MAX_SCREEN
	label.min_screen = NAMEPLATE_MIN_SCREEN
	label.font_size = 36
	label.outline_size = 8
	label.position.y = 1.9
	label.offset = Vector2(0.0, 22.0)  # up, leaving room for the HP bar under it
	return label


## Brings a pooled mob to life at `pos` as `inst`. `tick_offset` (0..AI_TICK) staggers AI ticks.
func spawn(inst: CreatureInstance, pos: Vector3, tick_offset: float, center: Vector3, p_wander_radius: float,
		rank: MobRank = null) -> void:
	unit = CombatUnit.create(inst, CombatConfig.MOB_DAMAGE_SCALE, 2)
	if rank != null:
		unit.hp_mult = rank.hp_mult
		unit.damage_scale *= rank.damage_mult
		unit.sync_from_instance()
	unit.heal_full()
	pack = []
	home = pos
	wander_center = center
	wander_radius = p_wander_radius
	asleep = false
	_settle = 2
	global_position = pos
	velocity = Vector3.ZERO
	target = null
	threat.reset()
	_tick_acc = tick_offset
	ability_timer = CombatConfig.MOB_ABILITY_INTERVAL * 0.4
	_set_species(inst.data)
	refresh_nameplate()
	targeted = false
	crowded = false
	_raise_plate(false)
	bar.reset()
	_bar_hp = unit.hp
	_set_pooled(false)
	_enter(State.IDLE)
	update_bar_visibility()


func is_alive() -> bool:
	return state != State.DEAD and state != State.POOLED


func is_hostile_target() -> bool:
	return is_alive() and state != State.EVADE


func is_engaged() -> bool:
	return state == State.CHASE or state == State.ATTACK


func get_instance() -> CreatureInstance:
	return unit.inst if unit != null else null


## Set by WorldCombat when the player targets / untargets this mob (red bar border).
func set_targeted(on: bool) -> void:
	targeted = on
	_raise_plate(on)
	bar.set_targeted(on)
	update_bar_visibility()


## Fill follows HP; only touches the material when HP changed.
func _sync_bar() -> void:
	if unit == null or is_equal_approx(unit.hp, _bar_hp):
		return
	_bar_hp = unit.hp
	bar.set_ratio(unit.hp_ratio())


## The target's name draws over the other plates.
func _raise_plate(on: bool) -> void:
	_nameplate.render_priority = 10 if on else 0
	_nameplate.outline_render_priority = 9 if on else -1


func _update_crowded() -> void:
	var radius: float = CombatConfig.CROWD_EXIT_RADIUS if crowded else CombatConfig.CROWD_RADIUS
	var others: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"hostile"):
		var other := node as WildMob
		if other != null and other != self and other.is_alive() and _flat_dist(global_position, other.global_position) <= radius:
			others += 1
	crowded = others >= CombatConfig.CROWD_OTHERS


## Bar: shown when targeted, fighting, hurt or near the trainer/creature; never while dead, evading or pooled.
## Name: always shown, except in a crowd, where only the target and hurt mobs keep it (and mobs that are neither
## fighting, hurt nor targeted lose their bar too).
func update_bar_visibility() -> void:
	var hurt: bool = unit != null and unit.hp < unit.max_hp
	_nameplate.visible = targeted or hurt or is_engaged() and not crowded or (not crowded and _near_player(CombatConfig.NAME_SHOW_DISTANCE))
	var show: bool = false
	if state != State.DEAD and state != State.EVADE and state != State.POOLED and unit != null:
		show = targeted or is_engaged() or hurt or (not crowded and _near_player(CombatConfig.BAR_SHOW_DISTANCE))
	bar.set_shown(show)


func _near_player(dist: float) -> bool:
	for group: StringName in [&"player", &"creature_avatar"]:
		var node := get_tree().get_first_node_in_group(group) as Node3D
		if node != null and node.is_visible_in_tree() and _flat_dist(global_position, node.global_position) <= dist:
			return true
	return false


## Nameplate "Leafkit Lv4", coloured by the level difference to the active creature.
func refresh_nameplate() -> void:
	if unit == null:
		return
	var active := GameManager.get_active()
	var ref_level: int = active.level if active != null else unit.inst.level
	_nameplate.text = "%s Lv%d" % [unit.inst.get_display_name(), unit.inst.level]
	_nameplate.modulate = CombatMath.level_color(unit.inst.level - ref_level)


## Damage from the controlled creature. Returns false (nothing happens) while evading or dead.
## The mob turns on `attacker` if it was not fighting yet.
func take_hit(amount: float, attacker: Node3D) -> bool:
	if not is_hostile_target():
		return false
	unit.take_damage(amount)
	PaintedLook.hit_flash(_model)
	_sync_bar()
	if unit.is_dead():
		_enter(State.DEAD)
		died.emit(self)
		return true
	if not is_engaged() and attacker != null:
		_turn_on(attacker)
	_play_once(CreatureModel.HIT_CLIPS)
	update_bar_visibility()
	return true


## Starts chasing `who` (pulled by the player's first hit or a debug spawn).
func pull(who: Node3D) -> void:
	if state == State.IDLE or state == State.WANDER:
		_turn_on(who)


func _turn_on(who: Node3D) -> void:
	target = who
	var creature := who as CreatureAvatar
	if creature != null:
		threat.add(creature.slot, CombatConfig.AGGRO_THREAT)
	_enter(State.CHASE)
	aggroed.emit(self)


## The trio slot it is attacking, or -1.
func target_slot() -> int:
	var creature: CreatureAvatar = target as CreatureAvatar if is_instance_valid(target) else null
	return creature.slot if creature != null else -1


## Picks the creature to attack from the threat table (10 Hz, and at once when one faints). When the current one can't
## be fought any more and nobody has threat, the nearest takes its place.
func retarget() -> void:
	if not is_engaged() or (is_instance_valid(target) and target != null and not target is CreatureAvatar):
		return  # tests chase plain nodes
	var alive: int = 0
	var nearest: CreatureAvatar = null
	for node: Node in get_tree().get_nodes_in_group(&"mob_target"):
		var creature := node as CreatureAvatar
		if creature == null or not creature.is_visible_in_tree() or CombatConfig.is_safe(creature.global_position):
			continue
		alive |= 1 << creature.slot
		if nearest == null or _flat_dist(global_position, creature.global_position) < _flat_dist(global_position, nearest.global_position):
			nearest = creature
	var current: int = target_slot()
	var slot: int = threat.pick(current, alive)
	if slot < 0 and nearest != null:
		slot = nearest.slot
	if slot < 0 or slot == current:
		return
	for node: Node in get_tree().get_nodes_in_group(&"mob_target"):
		var creature := node as CreatureAvatar
		if creature != null and creature.slot == slot:
			target = creature
			_best_dist = INF
			_stuck = 0.0


## Forces an evade (defeat, possession lost).
func force_evade() -> void:
	if is_alive() and state != State.EVADE:
		_enter(State.EVADE)


## A failed orb: a short side-to-side shake of the model (no flash).
func shake() -> void:
	_shake = 0.5


## Removes the mob (caught): no death animation, straight back to the pool.
func remove() -> void:
	_set_pooled(true)


func _physics_process(delta: float) -> void:
	PaintedLook.tick_flash(_model, delta)
	if _settle > 0:
		_settle -= 1
		return
	if state == State.POOLED:
		return
	if state == State.DEAD:
		state_time -= delta
		if state_time <= 0.0:
			_set_pooled(true)
		return
	unit.focus = CombatConfig.FOCUS_MAX  # mobs pace abilities with ability_timer, not Focus
	var cast_done: int = unit.tick(delta, is_engaged())
	if cast_done >= 0 and state == State.ATTACK:
		strike.emit(self, unit.moves[cast_done])
	_tick_acc += delta
	if asleep:
		if _tick_acc < 1.0:
			return
		_set_asleep(not _near_player(CombatConfig.MOB_SLEEP_DISTANCE))
	if _tick_acc >= CombatConfig.AI_TICK:
		_think(_tick_acc)
		_tick_acc = 0.0
	if state == State.ATTACK:
		_attack_step(delta)
	_move(delta)
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta)
		_pivot.position.x = sin(_shake * 40.0) * 0.12 * (_shake / 0.5)


## 10 Hz decisions.
func _think(dt: float) -> void:
	threat.tick(dt)
	retarget()
	_think_state(dt)
	_push = _separation() if is_engaged() else Vector3.ZERO
	if state == State.IDLE or state == State.WANDER:
		_set_asleep(not _near_player(CombatConfig.MOB_SLEEP_DISTANCE))
	if state != State.POOLED:
		_sync_bar()
		_update_crowded()
		update_bar_visibility()


func _think_state(dt: float) -> void:
	match state:
		State.IDLE:
			state_time -= dt
			if not _look_for_target() and state_time <= 0.0:
				_move_to = _wander_point()
				_enter(State.WANDER)
		State.WANDER:
			if not _look_for_target() and _flat_dist(global_position, _move_to) < 0.5:
				_enter(State.IDLE)
		State.CHASE, State.ATTACK:
			if _should_evade(dt):
				_enter(State.EVADE)
				return
			var reach: float = CombatConfig.MOB_ATTACK_RANGE
			var d: float = _flat_dist(global_position, target.global_position)
			if state == State.CHASE and d <= reach:
				_enter(State.ATTACK)
			elif state == State.ATTACK and d > reach * 1.15:
				_enter(State.CHASE)
			if state == State.CHASE:
				_move_to = target.global_position
		State.EVADE:
			if _flat_dist(global_position, home) < 0.8:
				unit.heal_full()
				_sync_bar()
				target = null
				_enter(State.IDLE)
				evaded.emit(self)


func _attack_step(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	_face(target.global_position, delta)
	if unit.is_casting():
		return
	if unit.take_swing():
		_play_once(CreatureModel.ATTACK_CLIPS)
		strike.emit(self, CombatMath.auto_move())
	ability_timer -= delta
	if ability_timer <= 0.0 and not unit.moves.is_empty():
		ability_timer = CombatConfig.MOB_ABILITY_INTERVAL
		var i: int = randi() % unit.moves.size()
		unit.gcd_left = 0.0
		unit.cooldowns[i] = 0.0
		if unit.begin(i):
			_play_once(CreatureModel.ATTACK_CLIPS)
			strike.emit(self, unit.moves[i])


## Starts the load grace: for `seconds`, mobs don't aggro on their own.
static func start_load_grace(seconds: float = CombatConfig.LOAD_GRACE) -> void:
	grace_until_msec = Time.get_ticks_msec() + roundi(seconds * 1000.0)


static func in_load_grace() -> bool:
	return Time.get_ticks_msec() < grace_until_msec


func _look_for_target() -> bool:
	if not aggro_enabled or in_load_grace() or CombatConfig.is_safe(global_position):
		return false
	var best: Node3D = null
	var best_d: float = CombatConfig.AGGRO_RADIUS
	for node: Node in get_tree().get_nodes_in_group(&"mob_target"):
		var t := node as Node3D
		if t == null or not t.is_visible_in_tree() or CombatConfig.is_safe(t.global_position):
			continue
		var d: float = _flat_dist(global_position, t.global_position)
		if d <= best_d:
			best_d = d
			best = t
	if best == null:
		return false
	_turn_on(best)
	return true


func _should_evade(dt: float) -> bool:
	if target == null or not is_instance_valid(target) or not target.is_visible_in_tree() or not target.is_in_group(&"mob_target"):
		return true
	if CombatConfig.is_safe(target.global_position):
		return true
	if _flat_dist(global_position, home) > CombatConfig.LEASH_RADIUS:
		return true
	if state == State.CHASE:
		var d: float = _flat_dist(global_position, target.global_position)
		if d < _best_dist - 0.05:
			_best_dist = d
			_stuck = 0.0
		else:
			_stuck += dt
			if _stuck >= CombatConfig.MOB_STUCK_SECONDS:
				return true
	return false


func _enter(new_state: State) -> void:
	_set_asleep(false)
	state = new_state
	_best_dist = INF
	_stuck = 0.0
	if new_state == State.EVADE or new_state == State.DEAD:
		bar.set_shown(false)
	match new_state:
		State.IDLE:
			_moving = false
			state_time = randf_range(2.0, 5.0)
			_loop(CreatureModel.IDLE_CLIPS)
		State.WANDER:
			_moving = true
			_speed = CombatConfig.MOB_WALK_SPEED
			_loop(CreatureModel.MOVE_CLIPS)
		State.CHASE:
			_moving = true
			_speed = CombatConfig.MOB_RUN_SPEED
			_loop(CreatureModel.MOVE_CLIPS)
		State.ATTACK:
			_moving = false
			_loop(CreatureModel.IDLE_CLIPS)
		State.EVADE:
			_moving = true
			_speed = CombatConfig.MOB_EVADE_SPEED
			_move_to = home
			unit.cancel_cast()
			target = null
			threat.reset()
			_loop(CreatureModel.MOVE_CLIPS)
			evade_started.emit(self)
		State.DEAD:
			_moving = false
			velocity = Vector3.ZERO
			unit.cancel_cast()
			threat.reset()
			state_time = CombatConfig.MOB_CORPSE_SECONDS
			_play_once(CreatureModel.DEATH_CLIPS)


## A sleeping mob stands still with its animation paused.
func _set_asleep(on: bool) -> void:
	if on == asleep:
		return
	asleep = on
	if _anim != null:
		_anim.active = not on


## The species model (null while the placeholder shows).
func model() -> Node3D:
	return _model


## It already has this species' model.
func wears(data: CreatureData) -> bool:
	return data == _species


## A light push away from mobs closer than MOB_SEPARATION, so a pack spreads around its target instead of
## standing on one point. Never pushes a fighting mob out of its attack range.
func _separation() -> Vector3:
	var push := Vector3.ZERO
	for node: Node in get_tree().get_nodes_in_group(&"hostile"):
		var other := node as WildMob
		if other == null or other == self or not other.is_engaged():
			continue
		push += Locomotion.push_away(global_position, other.global_position, CombatConfig.MOB_SEPARATION, get_index())
	if push == Vector3.ZERO or target == null or not is_instance_valid(target):
		return push.limit_length(1.0)
	if state == State.ATTACK:
		var out := Vector3(global_position.x - target.global_position.x, 0.0, global_position.z - target.global_position.z)
		var outward: float = push.dot(out.normalized())
		if outward > 0.0 and out.length() > CombatConfig.MOB_ATTACK_RANGE * 0.9:
			push -= out.normalized() * outward  # at the edge of its reach: only sideways
	return push.limit_length(1.0)


func _move(delta: float) -> void:
	var dir := Vector3.ZERO
	var speed: float = _speed
	if _moving:
		var to := Vector3(_move_to.x - global_position.x, 0.0, _move_to.z - global_position.z)
		if to.length_squared() > 0.04:
			dir = to.normalized()
			_face(_move_to, delta)
	var share: float = _push.length()
	if share > CombatConfig.MOB_SEPARATION_DEADZONE and is_engaged():
		var drift: Vector3 = _push * CombatConfig.MOB_SEPARATION_SPEED
		dir = dir * speed + drift if _moving else drift
		speed = 1.0  # dir now carries the velocity
	Locomotion.accelerate(self, dir, speed, 30.0, _gravity, delta)
	move_and_slide()


func _face(point: Vector3, delta: float) -> void:
	var to := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	if to.length_squared() > 0.001:
		_pivot.rotation.y = lerp_angle(_pivot.rotation.y, atan2(to.x, to.z), clampf(10.0 * delta, 0.0, 1.0))


func _wander_point() -> Vector3:
	var off := Vector2.from_angle(randf() * TAU) * wander_radius * sqrt(randf())
	return wander_center + Vector3(off.x, 0.0, off.y)


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _set_pooled(pooled: bool) -> void:
	if pooled:
		state = State.POOLED
		target = null
		velocity = Vector3.ZERO
		_push = Vector3.ZERO
		_moving = false
		targeted = false
		bar.set_targeted(false)
		bar.set_shown(false)
	visible = not pooled
	set_physics_process(not pooled)
	collision_layer = 0 if pooled else 64
	if pooled:
		remove_from_group(&"hostile")
	else:
		add_to_group(&"hostile")


## Swaps the model only when the species changes (instancing a glTF is the costly part).
func _set_species(data: CreatureData) -> void:
	_placeholder_mat.albedo_color = data.placeholder_color
	if data == _species:
		return
	_species = data
	if _model != null:
		_model.queue_free()
		_model = null
		_anim = null
	_model = CreatureModel.instance_species(data, FIT_SIZE)
	bar.position.y = data.plate_height
	_nameplate.position.y = data.plate_height
	_placeholder.visible = _model == null
	if _model != null:
		_pivot.add_child(_model)
		_anim = CreatureModel.find_animation_player(_model)
		if _anim != null:
			for list: Array[StringName] in [CreatureModel.IDLE_CLIPS, CreatureModel.MOVE_CLIPS]:
				var clip: StringName = CreatureModel.first_clip(_anim, list)
				if clip != &"":
					_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_anim_clip = &""


func _loop(clips: Array[StringName]) -> void:
	var clip: StringName = CreatureModel.first_clip(_anim, clips)
	if clip != &"" and clip != _anim_clip:
		_anim_clip = clip
		_anim.play(clip, 0.15)


func _play_once(clips: Array[StringName]) -> void:
	var clip: StringName = CreatureModel.first_clip(_anim, clips)
	if clip != &"":
		_anim_clip = clip
		_anim.play(clip, 0.1)
		if state != State.DEAD:
			var after: StringName = CreatureModel.first_clip(_anim, CreatureModel.IDLE_CLIPS if state == State.ATTACK else CreatureModel.MOVE_CLIPS)
			if after != &"":
				_anim.queue(after)
