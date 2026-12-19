class_name WorldScatter
extends Node3D
## About 2,000 trees and rocks over the hills: MultiMeshes per CELL with a visibility range, plus one
## StaticBody3D per cell holding the trunk and rock colliders. Deterministic (SCATTER_SEED). Keeps clear of the
## village, the wild zones and the path. Looks only: nothing here affects spawns.

const SCATTER_SEED: int = 99
const CELL: float = 128.0
const HALF: float = 500.0
## asset id (asset_manifest.json), instances, visibility range, min/max scale, steepest slope
const KINDS: Array[Dictionary] = [
	{"id": "tree", "count": 1100, "range": 420.0, "lo": 0.9, "hi": 1.8, "slope": 24.0},
	{"id": "tree_alt", "count": 500, "range": 420.0, "lo": 0.9, "hi": 1.7, "slope": 24.0},
	{"id": "rock", "count": 400, "range": 260.0, "lo": 0.5, "hi": 1.6, "slope": 45.0},
]
## Collider sizes come in steps of this much scale, so cells share a handful of shapes.
const SIZE_STEP: float = 0.1

var instance_total: int = 0
var collider_total: int = 0
var _bodies: Dictionary = {}
var _shapes: Dictionary = {}


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED
	for kind: Dictionary in KINDS:
		_scatter_kind(kind, rng)


func _scatter_kind(kind: Dictionary, rng: RandomNumberGenerator) -> void:
	var id := String(kind["id"])
	var cells: Dictionary = {}
	var placed: int = 0
	while placed < int(kind["count"]):
		var x: float = rng.randf_range(-HALF, HALF)
		var z: float = rng.randf_range(-HALF, HALF)
		var yaw: float = rng.randf() * TAU
		var size: float = rng.randf_range(float(kind["lo"]), float(kind["hi"]))
		# Clear of the village and wild zones, and of the path (which winds within |z| < 18).
		if Vector2(x, z).length() < 75.0 or (x > 20.0 and x < 125.0 and absf(z) < 36.0) or (x > 20.0 and absf(z) < 22.0):
			continue
		if WorldTerrain.slope_deg_at(x, z) > float(kind["slope"]):
			continue
		var cell := Vector2i(floori(x / CELL), floori(z / CELL))
		if not cells.has(cell):
			cells[cell] = [] as Array[Transform3D]
		var at := Vector3(x, WorldTerrain.height_at(x, z) - 0.1, z)
		(cells[cell] as Array[Transform3D]).append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), at))
		_add_collider(cell, id, at, size)
		placed += 1
	var parts: Array[Dictionary] = _mesh_parts(id)
	for cell: Vector2i in cells:
		for part: Dictionary in parts:
			_add_cell(cells[cell], part, _cell_origin(cell), float(kind["range"]))
	instance_total += placed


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
	var key: String = "%s%.1f" % ["rock" if id == "rock" else "tree", s]
	var shape: Shape3D = _shapes.get(key)
	if shape == null:
		if id == "rock":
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
	var up: float = 0.35 * s if id == "rock" else 1.5 * s
	body.shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY, at + Vector3.UP * up - body.position))
	collider_total += 1


func _add_cell(xforms: Array[Transform3D], part: Dictionary, origin: Vector3, view_range: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = part["mesh"]
	mm.instance_count = xforms.size()
	for i: int in xforms.size():
		var t: Transform3D = xforms[i] * (part["xform"] as Transform3D)
		t.origin -= origin
		mm.set_instance_transform(i, t)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.position = origin
	node.visibility_range_end = view_range
	add_child(node)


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
		out.append({"mesh": mi.mesh, "xform": t})
	slot.queue_free()
	if out.is_empty():
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.0
		mesh.bottom_radius = 1.2
		mesh.height = 1.2 if id == "rock" else 4.5
		mesh.radial_segments = 6
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.5, 0.5, 0.5) if id == "rock" else Color(0.2, 0.5, 0.22)
		mesh.material = mat
		out.append({"mesh": mesh, "xform": Transform3D(Basis.IDENTITY, Vector3.UP * mesh.height * 0.5)})
	return out
