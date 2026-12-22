extends Node3D
## A map's ground and its WorldTerrain provider (the only game script that knows the Terrain3D addon).
## With the addon it shows the map's ground scene (MapData.ground_scene). Without it (missing or broken on this
## platform), or when the map has no Terrain3D data, it builds plain green placeholder ground with collision from a
## 4 m height grid (<terrain_dir>/placeholder_heights.res; flat when that is missing too), so the game still runs.
## Untyped calls on purpose: the script still compiles with the addon removed.

## FORMAT_RF image of heights in the map's terrain_dir, one sample per PLACEHOLDER_STEP metres (tools/bake_terrain3d.gd).
const PLACEHOLDER_FILE: String = "placeholder_heights.res"
const PLACEHOLDER_STEP: float = 4.0
const PLACEHOLDER_COLOR: Color = Color(0.36, 0.5, 0.2)

## Tests: build the placeholder even when the addon is there.
@export var force_placeholder: bool = false

var _data: Object = null
var _grid: PackedFloat32Array = PackedFloat32Array()
var _grid_size: int = 0
## The heightmap's extent (MapData.world_min/max): samples are clamped inside it (Terrain3D has no height outside).
var _min := Vector2(-512.0, -512.0)
var _max := Vector2(511.0, 511.0)


func _enter_tree() -> void:
	WorldTerrain.register(self)


func _exit_tree() -> void:
	WorldTerrain.unregister(self)


func _ready() -> void:
	var map: MapData = MapRoot.data_of(self)
	var ground_scene: String = map.ground_scene if map != null else ""
	if map != null:
		_min = map.world_min
		_max = map.world_max - Vector2.ONE
	var heights: String = map.terrain_dir.path_join(PLACEHOLDER_FILE) if map != null and not map.terrain_dir.is_empty() else ""
	if not force_placeholder and ClassDB.class_exists(&"Terrain3D") and ResourceLoader.exists(ground_scene):
		var packed := load(ground_scene) as PackedScene
		var terrain: Node = packed.instantiate() if packed != null else null
		if terrain != null:
			add_child(terrain)
			_data = terrain.get(&"data")
	if _data == null:
		_build_placeholder(heights)


func is_placeholder() -> bool:
	return _data == null


func terrain_height(x: float, z: float) -> float:
	if _data == null:
		return _grid_height(x, z)
	# get_height() in Terrain3D 1.1.0 returns the sample at the lower corner, up to 0.8 m off the collision
	# mesh on steep ground, so blend the four corners (1 m grid) here.
	var x0: float = floorf(x)
	var z0: float = floorf(z)
	var near: float = lerpf(_sample(x0, z0), _sample(x0 + 1.0, z0), x - x0)
	var far: float = lerpf(_sample(x0, z0 + 1.0), _sample(x0 + 1.0, z0 + 1.0), x - x0)
	return lerpf(near, far, z - z0)


func _sample(x: float, z: float) -> float:
	var h: float = _data.call(&"get_height", Vector3(clampf(x, _min.x, _max.x), 0.0, clampf(z, _min.y, _max.y)))
	return 0.0 if is_nan(h) or is_inf(h) else h


# --- Placeholder ----------------------------------------------------------------------

func _grid_height(x: float, z: float) -> float:
	if _grid_size == 0:
		return 0.0
	var half: float = (_grid_size - 1) * 0.5
	var gx: float = x / PLACEHOLDER_STEP + half
	var gz: float = z / PLACEHOLDER_STEP + half
	if gx < 0.0 or gz < 0.0 or gx > _grid_size - 1 or gz > _grid_size - 1:
		return NAN
	var ix: int = mini(int(gx), _grid_size - 2)
	var iz: int = mini(int(gz), _grid_size - 2)
	var u: float = gx - ix
	var v: float = gz - iz
	var i: int = iz * _grid_size + ix
	# The same two triangles per cell as the mesh below.
	if u + v <= 1.0:
		return _grid[i] + u * (_grid[i + 1] - _grid[i]) + v * (_grid[i + _grid_size] - _grid[i])
	var far: float = _grid[i + _grid_size + 1]
	return far + (1.0 - u) * (_grid[i + _grid_size] - far) + (1.0 - v) * (_grid[i + 1] - far)


func _build_placeholder(heights: String) -> void:
	var image := load(heights) as Image if not heights.is_empty() and ResourceLoader.exists(heights) else null
	if image != null:
		_grid_size = image.get_width()
		_grid = image.get_data().to_float32_array()
	else:  # not even the heights: flat ground
		_grid_size = 257
		_grid.resize(_grid_size * _grid_size)
	var half: float = (_grid_size - 1) * 0.5
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for z: int in _grid_size:
		for x: int in _grid_size:
			var i: int = z * _grid_size + x
			verts.append(Vector3((x - half) * PLACEHOLDER_STEP, _grid[i], (z - half) * PLACEHOLDER_STEP))
			var dx: float = _grid[z * _grid_size + mini(x + 1, _grid_size - 1)] - _grid[z * _grid_size + maxi(x - 1, 0)]
			var dz: float = _grid[mini(z + 1, _grid_size - 1) * _grid_size + x] - _grid[maxi(z - 1, 0) * _grid_size + x]
			normals.append(Vector3(-dx, 2.0 * PLACEHOLDER_STEP, -dz).normalized())
			if x < _grid_size - 1 and z < _grid_size - 1:
				indices.append_array([i, i + 1, i + _grid_size, i + 1, i + _grid_size + 1, i + _grid_size])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = PLACEHOLDER_COLOR
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var view := MeshInstance3D.new()
	view.name = "PlaceholderGround"
	view.mesh = mesh
	add_child(view)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	add_child(body)
