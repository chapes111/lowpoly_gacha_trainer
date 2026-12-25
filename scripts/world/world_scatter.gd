class_name WorldScatter
extends Node3D
## About 2,000 trees, bushes and rocks over the hills: groves with clearings between them (their places come from
## terrain.json, which also darkens the ground under them), a few lone trees, and rock clusters on steeper ground.
## MultiMeshes per CELL with a visibility range, plus one StaticBody3D per cell holding the trunk and rock
## colliders (bushes have none). Deterministic (SCATTER_SEED). Keeps clear of the town and the path (the map's
## MapData.scatter_* rules) and of its quest givers. Looks only: nothing here affects spawns.

const SCATTER_SEED: int = 99
const CELL: float = 128.0
const GROVE_TREES: int = 1400
const LONE_TREES: int = 150
const BUSHES: int = 150
const ROCKS: int = 300
## Kinds (asset_manifest.json ids): visibility range, min/max scale.
const KINDS: Dictionary = {
	"tree": {"range": 420.0, "lo": 1.1, "hi": 2.0},
	"tree_alt": {"range": 420.0, "lo": 1.1, "hi": 1.9},
	"tree_round": {"range": 420.0, "lo": 1.0, "hi": 1.8},
	"tree_bushy": {"range": 420.0, "lo": 1.0, "hi": 1.7},
	"pine": {"range": 420.0, "lo": 1.1, "hi": 2.0},
	"pine_tall": {"range": 420.0, "lo": 1.1, "hi": 2.1},
	"bush": {"range": 160.0, "lo": 0.6, "hi": 1.1},
	"rock": {"range": 300.0, "lo": 0.5, "hi": 1.7},
	"rock_tall": {"range": 300.0, "lo": 0.5, "hi": 1.5},
	"rock_flat": {"range": 300.0, "lo": 0.5, "hi": 1.6},
}
const BROAD: Array[String] = ["tree", "tree_alt", "tree_round", "tree_bushy"]
const PINES: Array[String] = ["pine", "pine_tall"]
const ROCK_KINDS: Array[String] = ["rock", "rock_tall", "rock_flat"]
const TREE_SLOPE: float = 24.0
const ROCK_SLOPE: float = 45.0
## Trees in a grove keep this far apart (metres between trunks).
const TREE_GAP: float = 3.4
## Collider sizes come in steps of this much scale, so cells share a handful of shapes.
const SIZE_STEP: float = 0.1
## Group of the meshes of trees whose crowns hang over a way.
const OVERHANG: StringName = &"overhang_trees"
const OVER_SUFFIX: String = "|over"

var instance_total: int = 0
var collider_total: int = 0
## Trees standing in a grove (the rest are lone trees).
var grove_total: int = 0
var _rng := RandomNumberGenerator.new()
var _bodies: Dictionary = {}
var _shapes: Dictionary = {}
## kind -> cell -> Array of [Transform3D, Color]
var _placed: Dictionary = {}
## The map this scatter belongs to (its MapRoot's), set in _ready.
var _map: MapData = null


func _ready() -> void:
	_rng.seed = SCATTER_SEED
	_map = MapRoot.data_of(self)
	_place_groves(load_groves(_map))
	_place_trees(load_trees(_map))
	_place_lone_trees()
	_place_rocks()
	for key: String in _placed:
		var id: String = key.trim_suffix(OVER_SUFFIX)
		var parts: Array[Dictionary] = _mesh_parts(id)
		for cell: Vector2i in _placed[key]:
			for part: Dictionary in parts:
				var node := _add_cell(_placed[key][cell], part, _cell_origin(cell), float(KINDS[id]["range"]))
				if key.ends_with(OVER_SUFFIX):
					node.add_to_group(OVERHANG)
	_placed.clear()


## [x, z, radius, "broad" or "pine"] each, written by tools/generate_heightmap.py into the map's terrain.json.
static func load_groves(map: MapData = null) -> Array:
	var m: MapData = map if map != null else MapManager.current()
	var path: String = m.terrain_dir.path_join("terrain.json")
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return (meta as Dictionary).get("groves", []) if meta is Dictionary else []


## [x, z, kind, scale, overhangs] each: a map's explicit trees (a maze's walls of forest), from terrain.json.
static func load_trees(map: MapData = null) -> Array:
	var m: MapData = map if map != null else MapManager.current()
	var path: String = m.terrain_dir.path_join("terrain.json")
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return (meta as Dictionary).get("trees", []) if meta is Dictionary else []


## The explicit trees stand exactly where they are listed, with no colliders (the ground under them can't be reached).
## Those whose crowns hang over a way go into their own meshes (group OVERHANG), so the map render can leave them out.
func _place_trees(trees: Array) -> void:
	for t: Array in trees:
		var x: float = float(t[0])
		var z: float = float(t[1])
		var id: String = t[2]
		var turn := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * float(t[3]))
		var light: float = _rng.randf_range(0.66, 0.9)
		var tint := Color(light * 0.9, light, light * _rng.randf_range(0.86, 1.0))
		var cell := Vector2i(floori(x / CELL), floori(z / CELL))
		var key: String = id + OVER_SUFFIX if int(t[4]) == 1 else id
		if not _placed.has(key):
			_placed[key] = {}
		if not (_placed[key] as Dictionary).has(cell):
			_placed[key][cell] = []
		(_placed[key][cell] as Array).append([Transform3D(turn, Vector3(x, WorldTerrain.height_at(x, z) - 0.2, z)), tint])
		instance_total += 1


## Nothing grows this close to a quest giver (the hub's props stand within about 6 m).
const HUB_CLEAR: float = 12.0

## Map id -> PackedVector2Array of its quest givers' x/z.
static var _hubs: Dictionary = {}


## Clear of the map's town, the field outside its gate and its path (MapData.is_scatter_clear): where groves may be.
static func is_clear_of_town(x: float, z: float, map: MapData = null) -> bool:
	return (map if map != null else MapManager.current()).is_scatter_clear(x, z)


## is_clear_of_town and away from the map's quest givers: where a tree or rock may stand.
static func is_clear(x: float, z: float, map: MapData = null) -> bool:
	var m: MapData = map if map != null else MapManager.current()
	if not m.is_scatter_clear(x, z):
		return false
	if not _hubs.has(m.id):
		var spots := PackedVector2Array()
		for npc: NpcData in CreatureDB.get_npcs(m.id):
			spots.append(Vector2(npc.position.x, npc.position.z))
		_hubs[m.id] = spots
	for hub: Vector2 in _hubs[m.id] as PackedVector2Array:
		if hub.distance_squared_to(Vector2(x, z)) < HUB_CLEAR * HUB_CLEAR:
			return false
	return true


func _place_groves(groves: Array) -> void:
	var area: float = 0.0
	for g: Array in groves:
		area += float(g[2]) * float(g[2])
	for g: Array in groves:
		var share: float = float(g[2]) * float(g[2]) / area
		var kinds: Array[String] = PINES if g[3] == "pine" else BROAD
		# Two kinds per grove, one of them dominant, so each grove has its own character.
		var main_kind: String = kinds[_rng.randi() % kinds.size()]
		var other_kind: String = kinds[_rng.randi() % kinds.size()]
		var trunks: Array[Vector2] = []
		for i: int in roundi(GROVE_TREES * share):
			for attempt: int in 12:
				var p: Vector2 = _in_grove(g)
				var crowded: bool = false
				for q: Vector2 in trunks:
					crowded = crowded or p.distance_squared_to(q) < TREE_GAP * TREE_GAP
				if not crowded and _try_place(main_kind if _rng.randf() < 0.7 else other_kind, p.x, p.y, TREE_SLOPE):
					trunks.append(p)
					grove_total += 1
					break
		for i: int in roundi(BUSHES * share):
			var p: Vector2 = _in_grove(g)
			_try_place("bush", p.x, p.y, TREE_SLOPE)


## Thicker towards the middle.
func _in_grove(g: Array) -> Vector2:
	return Vector2(float(g[0]), float(g[1])) + Vector2.from_angle(_rng.randf() * TAU) * float(g[2]) * pow(_rng.randf(), 0.7)


func _place_lone_trees() -> void:
	var left: int = LONE_TREES
	while left > 0:
		var kind: String = BROAD[_rng.randi() % BROAD.size()]
		if _try_place(kind, _rng.randf_range(-_map.scatter_half, _map.scatter_half), _rng.randf_range(-_map.scatter_half, _map.scatter_half), TREE_SLOPE):
			left -= 1


## Clusters of 2 to 5, mostly where the ground is steeper.
func _place_rocks() -> void:
	var left: int = ROCKS
	while left > 0:
		var x: float = _rng.randf_range(-_map.scatter_half, _map.scatter_half)
		var z: float = _rng.randf_range(-_map.scatter_half, _map.scatter_half)
		if WorldTerrain.slope_deg_at(x, z) < 13.0 and _rng.randf() > 0.12:
			continue
		for i: int in mini(left, _rng.randi_range(2, 5)):
			var p := Vector2(x, z) + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.0, 5.0)
			if _try_place(ROCK_KINDS[_rng.randi() % ROCK_KINDS.size()], p.x, p.y, ROCK_SLOPE):
				left -= 1


func _try_place(id: String, x: float, z: float, max_slope: float) -> bool:
	if not is_clear(x, z, _map) or WorldTerrain.slope_deg_at(x, z) > max_slope:
		return false
	var kind: Dictionary = KINDS[id]
	var size: float = _rng.randf_range(float(kind["lo"]), float(kind["hi"]))
	var turn := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size)
	var at := Vector3(x, WorldTerrain.height_at(x, z) - 0.1, z)
	# Each one a little lighter, darker or more golden than the next.
	var light: float = _rng.randf_range(0.78, 1.0)
	var tint := Color(light, light * _rng.randf_range(0.92, 1.0), light * _rng.randf_range(0.8, 1.0))
	var cell := Vector2i(floori(x / CELL), floori(z / CELL))
	if not _placed.has(id):
		_placed[id] = {}
	if not (_placed[id] as Dictionary).has(cell):
		_placed[id][cell] = []
	(_placed[id][cell] as Array).append([Transform3D(turn, at), tint])
	instance_total += 1
	if id != "bush":
		_add_collider(cell, id, at, size)
	return true


static func _cell_origin(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL, 0.0, (cell.y + 0.5) * CELL)


## Same collider sizes as lowpoly_tree.tscn and the village rocks.
func _add_collider(cell: Vector2i, id: String, at: Vector3, size: float) -> void:
	var body: StaticBody3D = _bodies.get(cell)
	if body == null:
		body = StaticBody3D.new()
		body.position = _cell_origin(cell)
		_bodies[cell] = body
		add_child(body)
	var s: float = snappedf(size, SIZE_STEP)
	var key: String = "%s%.1f" % ["rock" if id in ROCK_KINDS else "tree", s]
	var shape: Shape3D = _shapes.get(key)
	if shape == null:
		if id in ROCK_KINDS:
			var ball := SphereShape3D.new()
			ball.radius = 0.85 * s
			shape = ball
		else:
			var trunk := CylinderShape3D.new()
			trunk.radius = 0.35 * s
			trunk.height = 3.0 * s
			shape = trunk
		_shapes[key] = shape
	var owner_id: int = body.create_shape_owner(body)
	body.shape_owner_add_shape(owner_id, shape)
	var up: float = 0.35 * s if id in ROCK_KINDS else 1.5 * s
	body.shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, at + Vector3.UP * up - body.position))
	collider_total += 1


func _add_cell(items: Array, part: Dictionary, origin: Vector3, view_range: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = part["mesh"]
	mm.instance_count = items.size()
	for i: int in items.size():
		var t: Transform3D = (items[i][0] as Transform3D) * (part["xform"] as Transform3D)
		t.origin -= origin
		mm.set_instance_transform(i, t)
		mm.set_instance_color(i, items[i][1])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.position = origin
	node.visibility_range_end = view_range
	add_child(node)
	return node


## The model's meshes with their transforms (manifest scale and offsets applied), or a primitive if missing.
func _mesh_parts(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var slot := ModelSlot.new()
	slot.asset_id = StringName(id)
	add_child(slot)
	for node: Node in slot.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var t: Transform3D = mi.transform
		var up: Node = mi.get_parent()
		while up != slot:
			t = (up as Node3D).transform * t
			up = up.get_parent()
		var mesh := mi.mesh.duplicate() as Mesh
		for i: int in mesh.get_surface_count():
			var mat := mi.get_active_material(i) as BaseMaterial3D
			if mat != null:
				mat = mat.duplicate() as BaseMaterial3D
				mat.vertex_color_use_as_albedo = true  # the colour of each instance
				mesh.surface_set_material(i, mat)
		out.append({"mesh": mesh, "xform": t})
	slot.queue_free()
	if out.is_empty():
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.0
		mesh.bottom_radius = 1.2
		mesh.height = 1.2 if id in ROCK_KINDS or id == "bush" else 4.5
		mesh.radial_segments = 6
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.57, 0.52, 0.45) if id in ROCK_KINDS else (Color(0.22, 0.42, 0.22) if id in PINES else Color(0.4, 0.57, 0.2))
		mat.vertex_color_use_as_albedo = true
		mesh.material = mat
		out.append({"mesh": mesh, "xform": Transform3D(Basis.IDENTITY, Vector3.UP * mesh.height * 0.5)})
	return out
