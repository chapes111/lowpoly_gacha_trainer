class_name MobSpawner
extends Node3D
## Fills the current map's spawn camps (AreaData.camps) near the player. It lives in the shell (scenes/main.tscn), so
## its pool outlasts map changes. A camp wakes within WAKE_RADIUS and sleeps beyond
## SLEEP_RADIUS unless one of its mobs is fighting; its respawn timers keep running while it sleeps. Mobs come from one
## shared pool of CombatConfig.MAX_MOBS bodies (created once, reused), nearest camps first, one spawn per physics frame.
## Freezes itself and its mobs while any menu holds the input lock.

signal mob_spawned(mob: WildMob)

const MOB_SCENE: PackedScene = preload("res://scenes/world/wild_mob.tscn")
## Seconds between looks at which camps are near.
const SCAN: float = 0.25


## A camp at runtime. `mobs[i]` is the living or dying mob in place i (null = empty), `ready_at[i]` the spawner clock
## from which an empty place may be filled.
class Camp extends RefCounted:
	var data: SpawnCamp
	var area: AreaData
	var awake: bool = false
	var mobs: Array[WildMob] = []
	var ready_at: PackedFloat32Array = PackedFloat32Array()
	var distance: float = INF


var camps: Array[Camp] = []
## The pool.
var mobs: Array[WildMob] = []
## Seconds this spawner has been running (menus stop it).
var clock: float = 0.0
var _scan_left: float = 0.0
## Camps with an empty place to fill, nearest first.
var _due: Array[Camp] = []
var _shape := SphereShape3D.new()
var _player: Node3D = null
## The map whose camps are filled.
var map_id: StringName = &""
## Map id -> {camp id: PackedFloat32Array of ready_at}: the camp timers of maps left this session (not saved), so a
## quick round trip doesn't refill cleared camps.
var _left_maps: Dictionary = {}


func _ready() -> void:
	add_to_group(&"mob_spawner")
	GameManager.input_lock_changed.connect(_on_input_lock_changed)
	_shape.radius = 0.6
	_build_camps(MapManager.current_id())
	for i: int in CombatConfig.MAX_MOBS:
		var mob := MOB_SCENE.instantiate() as WildMob
		mob.name = "Mob%d" % i
		add_child(mob)
		mob.died.connect(_free_place)
		mobs.append(mob)


func _build_camps(id: StringName) -> void:
	map_id = id
	camps.clear()
	_due.clear()
	var saved: Dictionary = _left_maps.get(id, {})
	for area: AreaData in CreatureDB.get_areas(id):
		for data: SpawnCamp in area.camps:
			var camp := Camp.new()
			camp.data = data
			camp.area = area
			camp.mobs.resize(data.count)
			camp.ready_at.resize(data.count)
			var times: PackedFloat32Array = saved.get(data.id, PackedFloat32Array())
			if times.size() == data.count:
				camp.ready_at = times
			camps.append(camp)


## Leaves the current map's camps (their mobs go back to the pool, their timers are kept for a return) and fills the
## camps of map `id` from now on.
func set_map(id: StringName) -> void:
	var keep: Dictionary = {}
	for camp: Camp in camps:
		var times: PackedFloat32Array = camp.ready_at.duplicate()
		for i: int in camp.mobs.size():
			if camp.mobs[i] != null:
				times[i] = clock  # alive when the trainer left: there again on return
		keep[camp.data.id] = times
	if not map_id.is_empty():
		_left_maps[map_id] = keep
	for mob: WildMob in mobs:
		mob.partner = null
		mob.pack = []
		if mob.state != WildMob.State.POOLED:
			mob.remove()
	_build_camps(id)
	_scan_left = 0.0


## The respawn clock time of each place of camp `camp_id` (tests: timers survive a round trip).
func ready_times(camp_id: StringName) -> PackedFloat32Array:
	for camp: Camp in camps:
		if camp.data.id == camp_id:
			return camp.ready_at
	return PackedFloat32Array()


## Sets when place `place` of camp `camp_id` may fill again (tests, debug).
func set_ready_time(camp_id: StringName, place: int, at: float) -> void:
	for camp: Camp in camps:
		if camp.data.id == camp_id and place < camp.ready_at.size():
			camp.ready_at[place] = at
			if camp.mobs[place] != null:
				var mob: WildMob = camp.mobs[place]
				camp.mobs[place] = null
				mob.partner = null
				mob.remove()


func alive_count() -> int:
	var n: int = 0
	for mob: WildMob in mobs:
		n += 1 if mob.is_alive() else 0
	return n


func _physics_process(delta: float) -> void:
	clock += delta
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN
		if _player == null:
			_player = get_tree().get_first_node_in_group(&"player") as Node3D
		if _player != null:
			scan(_player.global_position)
	while not _due.is_empty():
		var camp: Camp = _due[0]
		var place: int = _open_place(camp)
		if place < 0:
			_due.remove_at(0)
			continue
		if not _fill(camp, place):
			_due.clear()  # the pool is empty: look again at the next scan
		return


## Wakes the camps around `pos`, puts far ones to sleep and lists the places to fill.
func scan(pos: Vector3) -> void:
	_due.clear()
	for camp: Camp in camps:
		camp.distance = Vector2(camp.data.position.x - pos.x, camp.data.position.z - pos.z).length()
		if camp.awake and camp.distance > CombatConfig.CAMP_SLEEP_RADIUS and not _is_fighting(camp):
			_sleep(camp)
		elif camp.distance <= CombatConfig.CAMP_WAKE_RADIUS:
			camp.awake = true
		if camp.awake and _open_place(camp) >= 0:
			_due.append(camp)
	_due.sort_custom(func(a: Camp, b: Camp) -> bool: return a.distance < b.distance)


func _is_fighting(camp: Camp) -> bool:
	for mob: WildMob in camp.mobs:
		if mob != null and (mob.is_engaged() or mob.state == WildMob.State.EVADE):
			return true
	return false


func _sleep(camp: Camp) -> void:
	camp.awake = false
	for i: int in camp.mobs.size():
		var mob: WildMob = camp.mobs[i]
		if mob != null:
			camp.mobs[i] = null
			mob.partner = null
			mob.remove()


func _open_place(camp: Camp) -> int:
	for i: int in camp.mobs.size():
		if camp.mobs[i] == null and camp.ready_at[i] <= clock:
			return i
	return -1


## Puts a mob in place `i` of `camp`. False when the pool has none left.
func _fill(camp: Camp, i: int) -> bool:
	var other: WildMob = camp.mobs[1 - i] if camp.mobs.size() == 2 else null
	if other != null and not other.is_alive():
		other = null
	var data: SpawnCamp = camp.data
	var kind: CreatureData = other.get_instance().data if other != null else data.pick_species()
	var mob := _free_mob(kind)
	if mob == null or kind == null:
		return false
	var at: Vector3 = spawn_point(data.position, data.wander_radius * 0.6)
	mob.spawn(CreatureInstance.create(kind, randi_range(data.min_level, data.max_level)), at,
		CombatConfig.AI_TICK * randf(), data.position, data.wander_radius)
	camp.mobs[i] = mob
	mob.partner = other
	if other != null:
		other.partner = mob
	mob_spawned.emit(mob)
	return true


## A pooled body, one that already wears this species' model if possible (swapping models is the costly part).
func _free_mob(kind: CreatureData) -> WildMob:
	var any: WildMob = null
	for mob: WildMob in mobs:
		if mob.state == WildMob.State.POOLED:
			if mob.wears(kind):
				return mob
			if any == null:
				any = mob
	return any


## A point on the ground within `spread` of `center`, clear of trees and rocks.
func spawn_point(center: Vector3, spread: float) -> Vector3:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _shape
	query.collision_mask = 1
	var at: Vector3 = center
	for attempt: int in 12:
		var off := Vector2.from_angle(randf() * TAU) * spread * sqrt(randf())
		at = center + Vector3(off.x, 0.0, off.y)
		if WorldTerrain.has_terrain():
			at.y = WorldTerrain.height_at(at.x, at.z)
		query.transform.origin = at + Vector3.UP * 1.2
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			break
	return at + Vector3.UP * 0.3


## Empties the place of a mob that died or was caught: it fills again after the camp's respawn delay.
## Debug (F1): camp respawn delays are multiplied by this, for this session.
static var respawn_scale: float = 1.0


func _free_place(mob: WildMob) -> void:
	mob.pack.erase(mob)  # the list is shared by the rest of its pack
	mob.pack = []
	if mob.partner != null:
		mob.partner.partner = null
		mob.partner = null
	for camp: Camp in camps:
		var i: int = camp.mobs.find(mob)
		if i >= 0:
			camp.mobs[i] = null
			camp.ready_at[i] = clock + camp.data.respawn_delay * respawn_scale
			return


## Takes a mob out of the world (caught).
func release(mob: WildMob) -> void:
	_free_place(mob)
	if mob.state != WildMob.State.POOLED:
		mob.remove()


## The camp a living mob belongs to, or null (a debug spawn).
func camp_of(mob: WildMob) -> SpawnCamp:
	for camp: Camp in camps:
		if camp.mobs.has(mob):
			return camp.data
	return null


func nearest_camp(pos: Vector3, area_id: StringName = &"") -> SpawnCamp:
	var best: SpawnCamp = null
	var best_d: float = INF
	for camp: Camp in camps:
		var d: float = camp.data.position.distance_squared_to(pos)
		if d < best_d and (area_id == &"" or camp.area.id == area_id):
			best_d = d
			best = camp.data
	return best


## The nearest camp with a mob you could fight, or null.
func nearest_live_camp(pos: Vector3) -> SpawnCamp:
	var best: SpawnCamp = null
	var best_d: float = INF
	for camp: Camp in camps:
		if camp.awake and camp.mobs.any(func(m: WildMob) -> bool: return m != null and m.is_hostile_target()):
			var d: float = camp.data.position.distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = camp.data
	return best


## Debug: an extra mob of the nearest camp's kind at `pos`, belonging to no camp; on a map without camps, a wild
## species at the active creature's level. Null when the pool is empty.
func spawn_at(pos: Vector3) -> WildMob:
	var data := nearest_camp(pos)
	var kind: CreatureData = data.pick_species() if data != null else CreatureDB.pick_weighted_wild()
	var mob := _free_mob(kind) if kind != null else null
	if mob != null:
		var active := GameManager.get_active()
		var level: int = randi_range(data.min_level, data.max_level) if data != null else (active.level if active != null else 5)
		mob.spawn(CreatureInstance.create(kind, level), pos, 0.0, pos, 2.0)
		mob_spawned.emit(mob)
	return mob


## Debug (F1): mobs of no camp around `center`, one pack. Fewer (or none) when the pool runs out.
func spawn_pack(kinds: Array[StringName], level: int, rank: MobRank, center: Vector3) -> Array[WildMob]:
	var out: Array[WildMob] = []
	for i: int in kinds.size():
		var kind: CreatureData = CreatureDB.get_creature(kinds[i])
		var mob := _free_mob(kind)
		if mob == null:
			break
		var at: Vector3 = spawn_point(center + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / kinds.size()) * 2.0, 0.5)
		mob.spawn(CreatureInstance.create(kind, level), at, CombatConfig.AI_TICK * randf(), at, 1.0, rank)
		out.append(mob)
		mob.pack = out
		mob_spawned.emit(mob)
	return out


func _on_input_lock_changed(is_locked: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if is_locked else Node.PROCESS_MODE_INHERIT
