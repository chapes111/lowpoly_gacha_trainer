extends Node
## Bakes assets/terrain/hills/{heightmap.r16,layers.rgb} into Terrain3D data and the ground scene:
##   godot --headless res://tools/bake_terrain3d.tscn

const DIR: String = "res://assets/terrain/hills"
const LAYERS: Array[Dictionary] = [
	{"name": "grass", "uv": 0.18}, {"name": "dirt", "uv": 0.2}, {"name": "rock", "uv": 0.1},
]

## No region_size here: Terrain3D 1.1.0 crashes when a scene sets it (the region files carry it anyway).
const GROUND_SCENE: String = """[gd_scene load_steps=3 format=3]

[ext_resource type="Terrain3DMaterial" path="res://assets/terrain/hills/t3d_material.tres" id="2"]
[ext_resource type="Terrain3DAssets" path="res://assets/terrain/hills/t3d_assets.tres" id="3"]

[node name="Terrain3D" type="Terrain3D"]
data_directory = "res://assets/terrain/hills/t3d"
material = ExtResource("2")
assets = ExtResource("3")
save_16_bit = true
collision_mode = 3
collision_layer = 1
"""


func _ready() -> void:
	GameManager.save_path = "user://terrain_bake_save.tres"  # never the real save
	_bake()
	get_tree().quit()


func _bake() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/terrain.json"))
	var size: int = int(meta["size"])
	var lo: float = meta["min_height"]
	var span: float = float(meta["max_height"]) - lo
	var raw: PackedByteArray = FileAccess.get_file_as_bytes(DIR + "/heightmap.r16")
	var rgb: PackedByteArray = FileAccess.get_file_as_bytes(DIR + "/layers.rgb")
	var heights := PackedFloat32Array()
	var control := PackedInt32Array()
	heights.resize(size * size)
	control.resize(size * size)
	for i: int in size * size:
		heights[i] = float(raw.decode_u16(i * 2)) / 65535.0 * span + lo
		# Base grass; the overlay is the stronger of dirt and rock.
		var dirt: int = rgb[i * 3 + 1]
		var rock: int = rgb[i * 3 + 2]
		control[i] = Terrain3DUtil.enc_base(0) | Terrain3DUtil.enc_overlay(1 if dirt >= rock else 2) | Terrain3DUtil.enc_blend(maxi(dirt, rock))
	var height_img := Image.create_from_data(size, size, false, Image.FORMAT_RF, heights.to_byte_array())
	var control_img := Image.create_from_data(size, size, false, Image.FORMAT_RF, control.to_byte_array())

	var root := Node3D.new()
	root.name = "WorldTerrain"
	var t := Terrain3D.new()
	t.name = "Terrain3D"
	root.add_child(t)
	add_child(root)
	root.owner = null
	t.owner = root
	t.region_size = Terrain3D.SIZE_256
	t.save_16_bit = true
	t.collision_mode = Terrain3DCollision.FULL_GAME
	t.collision_layer = 1
	t.material.world_background = Terrain3DMaterial.NONE
	t.material.max_regions = Terrain3DMaterial.MAX_REGIONS_64
	t.material.auto_shader_enabled = false
	for i: int in LAYERS.size():
		var ta := Terrain3DTextureAsset.new()
		ta.name = LAYERS[i]["name"]
		ta.albedo_texture = load("%s/textures/%s_alb_ht.png" % [DIR, ta.name])
		ta.normal_texture = load("%s/textures/%s_nrm_rgh.png" % [DIR, ta.name])
		ta.uv_scale = LAYERS[i]["uv"]
		t.assets.set_texture_asset(i, ta)
	t.data.import_images([height_img, control_img, null] as Array[Image], Vector3(-size * 0.5, 0.0, -size * 0.5), 0.0, 1.0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "/t3d"))
	t.data.save_directory(DIR + "/t3d")
	t.material.save(DIR + "/t3d_material.tres")
	t.assets.save(DIR + "/t3d_assets.tres")
	var h := PackedStringArray()
	for p: Vector3 in [Vector3.ZERO, Vector3(60, 0, 0), Vector3(200, 0, 100)]:
		h.append("%.3f" % t.data.get_height(p))
	print("BAKE regions=%d heights=%s" % [t.data.get_region_count(), ", ".join(h)])
	# Written as text: assigning a new material to a live Terrain3D (1.1.0) crashed the engine here.
	var out := FileAccess.open("res://scenes/world/terrain3d_ground.tscn", FileAccess.WRITE)
	out.store_string(GROUND_SCENE)
	out.close()
	# Coarse copy for the placeholder ground (Terrain3D missing): one sample per 4 m, edges included.
	const STEP: int = 4
	var coarse: int = size / STEP + 1
	var small := PackedFloat32Array()
	for z: int in coarse:
		for x: int in coarse:
			small.append(heights[mini(z * STEP, size - 1) * size + mini(x * STEP, size - 1)])
	ResourceSaver.save(Image.create_from_data(coarse, coarse, false, Image.FORMAT_RF, small.to_byte_array()), DIR + "/placeholder_heights.res", ResourceSaver.FLAG_COMPRESS)
	print("BAKE DONE")
