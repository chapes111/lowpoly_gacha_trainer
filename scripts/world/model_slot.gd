class_name ModelSlot
extends Node3D
## Swaps placeholder primitives for a real model, driven by res://assets/asset_manifest.json.
##
## Put this node next to the placeholder meshes. If the manifest has an entry for `asset_id`
## and the file exists, the model is instanced here and the named sibling placeholders are
## removed. If not, nothing happens and the primitives stay - so the game always runs.
##
## Manifest entry: either a path string, or
##   {"path": "res://assets/models/x.glb", "scale": 1.0, "y_offset": 0.0, "yaw_degrees": 0.0,
##    "offset": [0.0, 0.0, 0.0], "colors": "nature"}
## `offset` (optional) shifts an off-centre model pivot; it is added after scaling, in slot space.
## `colors` (optional) recolours materials by name: {"leafsGreen": [r, g, b]} in sRGB, or the name of a set in the
## manifest's "_palettes". It also removes the metallic shine glTF gives materials that don't say otherwise.
## `painted` (optional, characters): the painted look (PaintedLook), with `detail` px painted detail (256 default).
## `skin` (optional, characters): [r, g, b] in sRGB for the material named "Skin" (the Quaternius characters' is
## near-black); `skin_tone` (an NPC's NpcData.skin_tone), when its alpha is above 0, wins over it.

const MANIFEST_PATH: String = "res://assets/asset_manifest.json"

static var _manifest: Dictionary = {}
static var _manifest_loaded: bool = false
static var _recolored: Dictionary = {}

@export var asset_id: StringName = &""
## Names of sibling nodes (children of this node's parent) removed when the model loads.
@export var placeholder_names: PackedStringArray = PackedStringArray()
## Overrides the manifest's "skin" when alpha > 0 (sRGB).
@export var skin_tone: Color = Color(0, 0, 0, 0)


func _ready() -> void:
	var entry: Variant = _get_entry(asset_id)
	if entry == null:
		return

	var path: String = ""
	var scale_factor: float = 1.0
	var y_offset: float = 0.0
	var yaw: float = 0.0
	var offset: Vector3 = Vector3.ZERO
	if entry is String:
		path = entry
	elif entry is Dictionary:
		var d: Dictionary = entry
		path = String(d.get("path", ""))
		scale_factor = float(d.get("scale", 1.0))
		y_offset = float(d.get("y_offset", 0.0))
		yaw = deg_to_rad(float(d.get("yaw_degrees", 0.0)))
		var o: Variant = d.get("offset")
		if o is Array and (o as Array).size() == 3:
			offset = Vector3(float(o[0]), float(o[1]), float(o[2]))

	if path == "" or not ResourceLoader.exists(path):
		print_verbose("ModelSlot[%s]: '%s' not found, keeping placeholder." % [asset_id, path])
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var model := packed.instantiate() as Node3D
	if model == null:
		return

	model.scale = Vector3.ONE * scale_factor
	model.position = Vector3(0.0, y_offset, 0.0) + offset
	model.rotation.y = yaw
	add_child(model)
	bind_skins(model)
	var colors: Variant = (entry as Dictionary).get("colors") if entry is Dictionary else null
	var skin: Variant = (entry as Dictionary).get("skin") if entry is Dictionary else null
	if skin_tone.a > 0.0:
		skin = [skin_tone.r, skin_tone.g, skin_tone.b]
	if skin is Array:
		var table: Dictionary = (colors as Dictionary).duplicate() if colors is Dictionary else {}
		if colors is String and _manifest.get("_palettes") is Dictionary:
			table = ((_manifest["_palettes"] as Dictionary).get(colors, {}) as Dictionary).duplicate()
		table["Skin"] = skin
		colors = table
	if colors != null:
		_recolor(model, colors)
	if entry is Dictionary and bool((entry as Dictionary).get("painted", false)):
		PaintedLook.apply(model, &"", int((entry as Dictionary).get("detail", 256)))

	var parent_node := get_parent()
	for placeholder_name: String in placeholder_names:
		var placeholder := parent_node.get_node_or_null(placeholder_name)
		if placeholder != null:
			placeholder.queue_free()


## Some glTF imports (Godot 4.7, Quaternius characters) leave a skinned mesh's `skeleton` path empty:
## the bones animate but the mesh stays in its rest (T) pose. Point each such mesh at its nearest
## Skeleton3D ancestor. Returns how many meshes were fixed.
static func bind_skins(root: Node) -> int:
	var fixed: int = 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or mi.get_node_or_null(mi.skeleton) is Skeleton3D:
			continue
		var up: String = ".."
		var ancestor: Node = mi.get_parent()
		while ancestor != null and ancestor != root.get_parent():
			if ancestor is Skeleton3D:
				mi.skeleton = NodePath(up)
				fixed += 1
				break
			ancestor = ancestor.get_parent()
			up += "/.."
	return fixed


## Gives the model's surfaces recoloured materials, shared between all slots. Untextured ones become plain materials
## like the village's: every other mix of material options is one more shader to compile at start-up.
static func _recolor(model: Node, colors: Variant) -> void:
	var table: Dictionary = {}
	if colors is Dictionary:
		table = colors
	elif _manifest.get("_palettes") is Dictionary:
		table = (_manifest["_palettes"] as Dictionary).get(String(colors), {})
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for i: int in mi.mesh.get_surface_count() if mi.mesh != null else 0:
			var mat := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if mat == null:
				continue
			var c: Variant = table.get(mat.resource_name)
			var key: String = "%s %s %s" % [mat.resource_name, mat.albedo_color, c]
			if not _recolored.has(key):
				var copy: BaseMaterial3D = StandardMaterial3D.new() if mat.albedo_texture == null else mat.duplicate()
				copy.resource_name = mat.resource_name
				copy.albedo_color = mat.albedo_color
				copy.metallic = 0.0
				copy.roughness = 1.0
				if c is Array and (c as Array).size() == 3:
					copy.albedo_color = Color(float(c[0]), float(c[1]), float(c[2]))
				_recolored[key] = copy
			mi.set_surface_override_material(i, _recolored[key])


static func _get_entry(id: StringName) -> Variant:
	if not _manifest_loaded:
		_manifest_loaded = true
		if FileAccess.file_exists(MANIFEST_PATH):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
			if parsed is Dictionary:
				_manifest = parsed
	return _manifest.get(String(id))
