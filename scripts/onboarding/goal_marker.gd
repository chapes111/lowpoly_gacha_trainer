class_name GoalMarker
extends Node3D
## World marker for the active onboarding goal: a tall unshaded additive gold beam (no light, no
## shadows) plus a billboard distance label. Under reduced effects a flat ground ring replaces the beam;
## FxSettings is read here every frame, so any writer (F1 panel, Settings panel) takes effect at once.
## The label text only changes when the whole-metre distance does.

signal distance_changed(meters: int)

const BEAM_HEIGHT: float = 28.0
## The label floats this high over the goal, lowered (to LABEL_MIN_HEIGHT at most) while it would sit in the zone
## banner's band at the top of the screen (GameHUD: 110-204 px of 720).
const LABEL_HEIGHT: float = 4.0
const LABEL_MIN_HEIGHT: float = 2.2
const BANNER_CLEAR: float = 0.31
const LABEL_MAX_SCREEN: float = 0.026
const LABEL_MIN_SCREEN: float = 0.016
const BEAM_COLOR: Color = Color(1.0, 0.78, 0.3, 0.32)
const RING_COLOR: Color = Color(1.0, 0.82, 0.35)

var beam: MeshInstance3D
var ring: MeshInstance3D
var label: Label3D
## How often the distance label text was rewritten (the smoke test checks it is not every frame).
var updates: int = 0
## Hidden while true even with a target (e.g. "win a battle" while already standing in the grass).
var suppressed: bool = false

var _target: Node3D = null
var _target_name: String = ""
var _meters: int = -1
var _reduced: bool = false


func _ready() -> void:
	top_level = true
	beam = MeshInstance3D.new()
	beam.name = "Beam"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.5
	cyl.height = BEAM_HEIGHT
	cyl.radial_segments = 12
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	beam.mesh = cyl
	beam.position.y = BEAM_HEIGHT * 0.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam_mat.albedo_color = BEAM_COLOR
	beam.material_override = beam_mat
	add_child(beam)

	ring = MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 1.3
	torus.outer_radius = 1.6
	torus.rings = 24
	torus.ring_segments = 6
	ring.mesh = torus
	ring.position.y = 0.15
	ring.scale = Vector3(1.0, 0.25, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = RING_COLOR
	ring.material_override = ring_mat
	add_child(ring)

	var plate := NameplateLabel.new()  # world-sized, limited on screen: readable far off, not huge up close
	plate.near_distance = 0.0
	plate.far_distance = 1.0e9
	plate.max_screen = LABEL_MAX_SCREEN
	plate.min_screen = LABEL_MIN_SCREEN
	label = plate
	label.name = "Label"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.012
	label.font_size = 40
	label.outline_size = 10
	label.modulate = Color(1.0, 0.9, 0.55)
	label.outline_modulate = Color(0.1, 0.05, 0.0)
	label.position.y = LABEL_HEIGHT
	add_child(label)

	_reduced = FxSettings.is_reduced()
	_apply_style()
	visible = false


## `target` null hides the marker. `target_name` is shown with the distance ("Shrine · 23 m").
func set_target(target: Node3D, target_name: String) -> void:
	_target = target
	_target_name = target_name
	_meters = -1
	_update()


func get_target() -> Node3D:
	return _target if is_instance_valid(_target) else null


func get_target_name() -> String:
	return _target_name


func get_meters() -> int:
	return _meters


func _process(_delta: float) -> void:
	_update()


func _update() -> void:
	var reduced: bool = FxSettings.is_reduced()
	if reduced != _reduced:
		_reduced = reduced
		_apply_style()
	var target := get_target()
	visible = target != null and not suppressed
	if not visible:
		return
	global_position = target.global_position
	_clear_banner()
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if player == null:
		return
	var flat := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z)
	var meters: int = roundi(flat.length())
	if meters == _meters:
		return
	_meters = meters
	label.text = "%s · %d m" % [_target_name, meters]
	updates += 1
	distance_changed.emit(meters)


## Lowers the label while it would overlap the zone banner's band (the top BANNER_CLEAR of the screen).
func _clear_banner() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var h: float = get_viewport().get_visible_rect().size.y
	var y: float = LABEL_HEIGHT
	while y > LABEL_MIN_HEIGHT:
		var at: Vector3 = global_position + Vector3(0.0, y, 0.0)
		if cam.is_position_behind(at) or cam.unproject_position(at).y > h * BANNER_CLEAR:
			break
		y -= 0.2
	label.position.y = maxf(y, LABEL_MIN_HEIGHT)


func _apply_style() -> void:
	beam.visible = not _reduced
	ring.visible = _reduced
