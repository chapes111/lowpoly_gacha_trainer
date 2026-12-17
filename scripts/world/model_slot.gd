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
##    "offset": [0.0, 0.0, 0.0]}
## `offset` (optional) shifts an off-centre model pivot; it is added after scaling, in slot space.

const MANIFEST_PATH: String = "res://assets/asset_manifest.json"

static var _manifest: Dictionary = {}
static var _manifest_loaded: bool = false

@export var asset_id: StringName = &""
## Names of sibling nodes (children of this node's parent) removed when the model loads.
@export var placeholder_names: PackedStringArray = PackedStringArray()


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


static func _get_entry(id: StringName) -> Variant:
	if not _manifest_loaded:
		_manifest_loaded = true
		if FileAccess.file_exists(MANIFEST_PATH):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
			if parsed is Dictionary:
				_manifest = parsed
	return _manifest.get(String(id))
