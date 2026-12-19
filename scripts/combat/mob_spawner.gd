class_name MobSpawner
extends Node3D
## Keeps a world-combat zone stocked with wild mobs: up to zone.spawn_max_alive at once (and never more than
## CombatConfig.MAX_MOBS over all spawners), each slot respawning zone.spawn_respawn_delay seconds after its
## mob died or was caught. Species and levels come from the zone's entries (CreatureDB.pick_from_zone);
## spawn points are random inside the zone's TallGrassZone boxes. Mob nodes are pooled (created once, reused).
## Freezes itself and its mobs while any menu holds the input lock.

signal mob_spawned(mob: WildMob)

const MOB_SCENE: PackedScene = preload("res://scenes/world/wild_mob.tscn")

@export var zone_id: StringName = &""

var zone: WildZoneData = null
var mobs: Array[WildMob] = []
## Seconds until each slot may spawn again (0 = ready).
var _respawn: PackedFloat32Array = PackedFloat32Array()
var _patches: Array[AABB] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"mob_spawner")
	zone = CreatureDB.get_zone(zone_id)
	if zone == null or not zone.world_combat:
		set_physics_process(false)
		return
	GameManager.input_lock_changed.connect(_on_input_lock_changed)
	_rng.randomize()
	var count: int = maxi(0, zone.spawn_max_alive)
	_respawn.resize(count)
	for i: int in count:
		var mob := MOB_SCENE.instantiate() as WildMob
		mob.name = "Mob%d" % i
		add_child(mob)
		mob.died.connect(_on_mob_gone.bind(i))
		mobs.append(mob)
		_respawn[i] = 0.3 * float(i)  # staggered first spawns
	_find_patches.call_deferred()


func _find_patches() -> void:
	_patches.clear()
	for node: Node in get_tree().get_nodes_in_group(&"tall_grass"):
		var patch := node as TallGrassZone
		if patch == null or patch.zone_data == null or patch.zone_data.id != zone_id:
			continue
		var size: Vector3 = patch.zone_size
		var centre: Vector3 = patch.global_position
		_patches.append(AABB(Vector3(centre.x - size.x * 0.5, centre.y, centre.z - size.z * 0.5), Vector3(size.x, size.y, size.z)))


func alive_count() -> int:
	var n: int = 0
	for mob: WildMob in mobs:
		if mob.is_alive():
			n += 1
	return n


func _physics_process(delta: float) -> void:
	if _patches.is_empty():
		return
	for i: int in mobs.size():
		var mob: WildMob = mobs[i]
		if mob.state != WildMob.State.POOLED:
			continue
		if _respawn[i] > 0.0:
			_respawn[i] = maxf(0.0, _respawn[i] - delta)
			if _respawn[i] > 0.0:
				continue
		if live_total(get_tree()) >= CombatConfig.MAX_MOBS:
			_respawn[i] = 1.0  # global cap reached: try again in a second
			continue
		spawn_slot(i)


## Live mobs over every spawner in the tree (the CombatConfig.MAX_MOBS cap).
static func live_total(tree: SceneTree) -> int:
	var n: int = 0
	for node: Node in tree.get_nodes_in_group(&"mob_spawner"):
		n += (node as MobSpawner).alive_count()
	return n


## Spawns slot `i` now (returns the mob, or null when the slot is busy or the zone has no patches).
func spawn_slot(i: int, pos: Variant = null) -> WildMob:
	var mob: WildMob = mobs[i]
	if mob.state != WildMob.State.POOLED or _patches.is_empty():
		return null
	var inst: CreatureInstance = CreatureDB.roll_zone_encounter(zone)
	if inst == null:
		return null
	var box: AABB = _patches[_rng.randi() % _patches.size()]
	var at: Vector3 = pos if pos is Vector3 else Vector3(
		_rng.randf_range(box.position.x + 1.0, box.end.x - 1.0), box.position.y + 0.5,
		_rng.randf_range(box.position.z + 1.0, box.end.z - 1.0))
	if pos == null and WorldTerrain.has_terrain():
		at.y = WorldTerrain.height_at(at.x, at.z) + 0.5
	mob.spawn(inst, at, box, CombatConfig.AI_TICK * float(i) / float(maxi(mobs.size(), 1)))
	mob_spawned.emit(mob)
	return mob


## A mob that died (via its corpse timer) or was caught frees its slot: respawn after the delay.
func release(mob: WildMob) -> void:
	var i: int = mobs.find(mob)
	if i < 0:
		return
	if mob.state != WildMob.State.POOLED:
		mob.remove()
	_on_mob_gone(mob, i)


func _on_mob_gone(_mob: WildMob, i: int) -> void:
	_respawn[i] = zone.spawn_respawn_delay


## Nearest free slot's mob spawned at `pos` (debug "force encounter"). Null when every slot is busy.
func spawn_at(pos: Vector3) -> WildMob:
	for i: int in mobs.size():
		if mobs[i].state == WildMob.State.POOLED:
			return spawn_slot(i, pos)
	return null


func _on_input_lock_changed(is_locked: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if is_locked else Node.PROCESS_MODE_INHERIT
