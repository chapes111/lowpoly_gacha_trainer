@tool
extends EditorScenePostImport
## Post-import script for the character and creature glTFs (set as import_script/path in their .import files).
## Bakes, per vertex and in the rest pose:
##   COLOR.r   ambient occlusion: the model's meshes voxelised together, short rays from each vertex, plus a soft
##             darkening towards the feet. The painted shader multiplies albedo by it; the stock materials ignore it.
##   TANGENT   the position-averaged (smoothed) normal, for the painted outline pass: hard edges would split the hull.
##             These models have no normal maps, so nothing else reads the tangents.
## The source files are untouched; the result lives in the import cache, so every machine gets it from a plain
## import (no Blender). Meshes with blend shapes are left alone. Each baked mesh gets meta "painted_ao" = true.

const GRID: int = 40            ## voxels along the model's longest side
const STEPS: int = 12           ## voxels a ray marches
const RAYS: int = 24            ## directions on the sphere (only those in the normal's hemisphere are used)
const MIN_AO: float = 0.3
const FOOT_DARK: float = 0.72   ## AO at the very bottom of the model (1.0 at a third of its height)
const MERGE_ANGLE: float = 25.0


func _post_import(scene: Node) -> Object:
	var meshes: Array[MeshInstance3D] = []
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).get_blend_shape_count() == 0:
			meshes.append(mi)
	if meshes.is_empty():
		return scene
	# Every triangle in the scene root's space.
	var tris := PackedVector3Array()
	var xforms: Dictionary = {}
	for mi: MeshInstance3D in meshes:
		var xf := _to_root(mi, scene)
		xforms[mi] = xf
		for s: int in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx := PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
				idx = arrays[Mesh.ARRAY_INDEX]
			if idx.size() >= 3:
				for t: int in range(0, idx.size() - 2, 3):
					tris.append(xf * pos[idx[t]])
					tris.append(xf * pos[idx[t + 1]])
					tris.append(xf * pos[idx[t + 2]])
			else:
				for t: int in range(0, pos.size() - 2, 3):
					tris.append(xf * pos[t])
					tris.append(xf * pos[t + 1])
					tris.append(xf * pos[t + 2])
	if tris.is_empty():
		return scene
	var box := AABB(tris[0], Vector3.ZERO)
	for p: Vector3 in tris:
		box = box.expand(p)
	var longest: float = maxf(box.size.x, maxf(box.size.y, box.size.z))
	if longest <= 0.0:
		return scene
	var cell: float = longest / float(GRID)
	var origin: Vector3 = box.position - Vector3.ONE * cell * 2.0
	var dims := Vector3i((box.size / cell).ceil()) + Vector3i(5, 5, 5)
	var solid := PackedByteArray()
	solid.resize(dims.x * dims.y * dims.z)
	_voxelise(tris, solid, dims, origin, cell)
	var dirs := _sphere(RAYS)
	for mi: MeshInstance3D in meshes:
		mi.mesh = _bake_mesh(mi.mesh as ArrayMesh, xforms[mi], solid, dims, origin, cell, dirs, box)
	return scene


func _to_root(node: Node3D, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Marks every voxel a triangle passes through (points sampled at half a voxel).
func _voxelise(tris: PackedVector3Array, solid: PackedByteArray, dims: Vector3i, origin: Vector3, cell: float) -> void:
	for t: int in range(0, tris.size(), 3):
		var a: Vector3 = tris[t]
		var b: Vector3 = tris[t + 1]
		var c: Vector3 = tris[t + 2]
		var edge: float = maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
		var steps: int = clampi(ceili(edge / (cell * 0.5)), 1, 64)
		for i: int in steps + 1:
			for j: int in steps + 1 - i:
				var p: Vector3 = a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
				var v := Vector3i(((p - origin) / cell).floor())
				solid[(v.z * dims.y + v.y) * dims.x + v.x] = 1


func _sphere(count: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var golden: float = PI * (3.0 - sqrt(5.0))
	for i: int in count:
		var y: float = 1.0 - (float(i) + 0.5) / count * 2.0
		var r: float = sqrt(1.0 - y * y)
		out.append(Vector3(cos(golden * i) * r, y, sin(golden * i) * r))
	return out


func _occlusion(p: Vector3, n: Vector3, solid: PackedByteArray, dims: Vector3i, origin: Vector3, cell: float,
		dirs: PackedVector3Array) -> float:
	var hit: float = 0.0
	var total: float = 0.0
	var start: Vector3 = (p + n * cell * 1.5 - origin) / cell
	for d: Vector3 in dirs:
		var w: float = d.dot(n)
		if w <= 0.1:
			continue
		total += w
		for s: int in range(1, STEPS + 1):
			var v := Vector3i((start + d * s).floor())
			if v.x < 0 or v.y < 0 or v.z < 0 or v.x >= dims.x or v.y >= dims.y or v.z >= dims.z:
				break
			if solid[(v.z * dims.y + v.y) * dims.x + v.x] != 0:
				hit += w * (1.0 - float(s - 1) / STEPS * 0.5)  # near hits count more
				break
	return hit / total if total > 0.0 else 0.0


func _bake_mesh(mesh: ArrayMesh, xf: Transform3D, solid: PackedByteArray, dims: Vector3i, origin: Vector3, cell: float,
		dirs: PackedVector3Array, box: AABB) -> ArrayMesh:
	var im := ImporterMesh.new()
	im.set_name(mesh.resource_name)
	var basis_n: Basis = xf.basis.inverse().transposed()
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		if nrm.size() != pos.size():
			im.add_surface(mesh.surface_get_primitive_type(s), arrays, [], {}, mesh.surface_get_material(s), mesh.surface_get_name(s))
			continue
		# Smoothed normals and AO, averaged over vertices that share a position (no seams at UV splits).
		var groups: Dictionary = {}
		for i: int in pos.size():
			var key := Vector3i((pos[i] * 10000.0).round())
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(i)
		var colors := PackedColorArray()
		colors.resize(pos.size())
		var tangents := PackedFloat32Array()
		tangents.resize(pos.size() * 4)
		for key: Vector3i in groups:
			var members: Array = groups[key]
			var smooth := Vector3.ZERO
			for i: int in members:
				smooth += nrm[i]
			smooth = smooth.normalized() if smooth.length() > 0.0001 else nrm[members[0]]
			var wp: Vector3 = xf * pos[members[0]]
			var wn: Vector3 = (basis_n * smooth).normalized()
			var occl: float = _occlusion(wp, wn, solid, dims, origin, cell, dirs)
			var height: float = clampf((wp.y - box.position.y) / maxf(box.size.y, 0.001) * 3.0, 0.0, 1.0)
			var ao: float = clampf(1.0 - occl * 1.15, MIN_AO, 1.0) * lerpf(FOOT_DARK, 1.0, smoothstep(0.0, 1.0, height))
			for i: int in members:
				colors[i] = Color(ao, ao, ao, 1.0)
				tangents[i * 4] = smooth.x
				tangents[i * 4 + 1] = smooth.y
				tangents[i * 4 + 2] = smooth.z
				tangents[i * 4 + 3] = 1.0
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TANGENT] = tangents
		var flags: int = mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		im.add_surface(mesh.surface_get_primitive_type(s), arrays, [], {}, mesh.surface_get_material(s), mesh.surface_get_name(s), flags)
	im.generate_lods(MERGE_ANGLE, 60.0, [])
	var out: ArrayMesh = im.get_mesh()
	out.resource_name = mesh.resource_name
	out.set_meta(&"painted_ao", true)
	if mesh.shadow_mesh != null:
		im.create_shadow_mesh()
		out.shadow_mesh = im.get_shadow_mesh().get_mesh() if im.get_shadow_mesh() != null else null
	return out
