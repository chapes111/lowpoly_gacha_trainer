class_name OverheadBar
extends Node3D
## World-space HP bar over a wild mob: three QuadMesh quads (border, background, fill) drawn by one small
## billboard shader with a fixed on-screen size and no depth test (no SubViewport). The fill scales in x
## from its left edge inside the shader (`ratio`), so it stays left-anchored on a billboard.
## Border, background and both border colours are shared static materials; each bar owns one fill material,
## made once and reused with its pooled mob. Values change only when HP or targeting changes.

## Sizes in fixed-size units (the same space as Label3D.pixel_size * pixels): about 56 x 6 px at 720p.
const WIDTH: float = 0.13
const HEIGHT: float = 0.014
const PAD: float = 0.004
## Vertical offset of the bar centre below the node origin (the nameplate sits above it).
const Y_OFFSET: float = -0.012
const BORDER_GRAY: Color = Color(0.23, 0.23, 0.23, 0.95)
const BORDER_RED: Color = Color(1.0, 0.16, 0.16, 1.0)
const BACKGROUND: Color = Color(0.05, 0.05, 0.05, 0.8)
const GREEN: Color = Color(0.3, 0.85, 0.3)
const YELLOW: Color = Color(1.0, 0.85, 0.2)
const RED: Color = Color(0.95, 0.25, 0.2)

const SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, blend_mix, shadows_disabled;
uniform vec4 color : source_color = vec4(1.0);
uniform float ratio = 1.0;
uniform float left = 0.0;
void vertex() {
	VERTEX.x = left + (VERTEX.x - left) * ratio;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float sc;
	if (PROJECTION_MATRIX[3][3] != 0.0) {
		sc = abs(1.0 / (2.0 * PROJECTION_MATRIX[1][1])) * 2.0;
	} else {
		sc = -MODELVIEW_MATRIX[3].z;
	}
	MODELVIEW_MATRIX[0] *= sc;
	MODELVIEW_MATRIX[1] *= sc;
	MODELVIEW_MATRIX[2] *= sc;
}
void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
"""

static var _shader: Shader = null
static var _mat_border_gray: ShaderMaterial = null
static var _mat_border_red: ShaderMaterial = null
static var _mat_background: ShaderMaterial = null
static var _mesh_border: QuadMesh = null
static var _mesh_bar: QuadMesh = null
## True once warm_up() has drawn a bar (the shader is compiled before the first real one shows).
static var warmed_up: bool = false
static var _first_show_reported: bool = false

var border: MeshInstance3D
var background: MeshInstance3D
var fill: MeshInstance3D
var fill_material: ShaderMaterial
var ratio: float = 1.0
var targeted: bool = false


static func _material(color: Color, priority: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.render_priority = priority
	mat.set_shader_parameter(&"color", color)
	mat.set_shader_parameter(&"ratio", 1.0)
	mat.set_shader_parameter(&"left", -WIDTH * 0.5)
	return mat


static func _ensure_shared() -> void:
	if _shader != null:
		return
	_shader = Shader.new()
	_shader.code = SHADER_CODE
	_mat_border_gray = _material(BORDER_GRAY, 3)
	_mat_border_red = _material(BORDER_RED, 3)
	_mat_background = _material(BACKGROUND, 4)
	_mesh_border = QuadMesh.new()
	_mesh_border.size = Vector2(WIDTH + PAD * 2.0, HEIGHT + PAD * 2.0)
	_mesh_border.center_offset = Vector3(0.0, Y_OFFSET, 0.0)
	_mesh_bar = QuadMesh.new()
	_mesh_bar.size = Vector2(WIDTH, HEIGHT)
	_mesh_bar.center_offset = Vector3(0.0, Y_OFFSET, 0.0)


static func fill_color(r: float) -> Color:
	if r > 0.5:
		return GREEN
	if r > 0.25:
		return YELLOW
	return RED


static func border_material(is_target: bool) -> ShaderMaterial:
	_ensure_shared()
	return _mat_border_red if is_target else _mat_border_gray


## Draws one bar in front of `camera` for 2 frames (behind the start menu overlay), then frees it, so the
## browser compiles the shader before the first real bar appears.
static func warm_up(camera: Camera3D) -> void:
	if warmed_up or camera == null:
		return
	var bar := OverheadBar.new()
	camera.add_child(bar)
	bar.position = Vector3(0.0, 0.0, -2.0)
	bar.visible = true
	await camera.get_tree().process_frame
	await camera.get_tree().process_frame
	await camera.get_tree().process_frame
	warmed_up = true
	if is_instance_valid(bar):
		bar.queue_free()


func _ready() -> void:
	_ensure_shared()
	border = _quad("Border", _mesh_border, _mat_border_gray)
	background = _quad("Background", _mesh_bar, _mat_background)
	fill_material = _material(GREEN, 5)
	fill = _quad("Fill", _mesh_bar, fill_material)
	visible = false


func _quad(node_name: String, mesh: QuadMesh, mat: ShaderMaterial) -> MeshInstance3D:
	var quad := MeshInstance3D.new()
	quad.name = node_name
	quad.mesh = mesh
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.extra_cull_margin = 4.0  # the shader moves vertices; keep the quad from being frustum-culled early
	add_child(quad)
	return quad


## Fill to `r` (0..1) and its colour. Does nothing when unchanged.
func set_ratio(r: float) -> void:
	r = clampf(r, 0.0, 1.0)
	if is_equal_approx(r, ratio):
		return
	var old_color: Color = fill_color(ratio)
	ratio = r
	fill_material.set_shader_parameter(&"ratio", r)
	var new_color: Color = fill_color(r)
	if new_color != old_color:
		fill_material.set_shader_parameter(&"color", new_color)


func set_targeted(on: bool) -> void:
	if on == targeted:
		return
	targeted = on
	border.material_override = border_material(on)


## Back to a full, untargeted bar (a pooled shell reused).
func reset() -> void:
	ratio = 1.0
	fill_material.set_shader_parameter(&"ratio", 1.0)
	fill_material.set_shader_parameter(&"color", GREEN)
	set_targeted(false)


func set_shown(on: bool) -> void:
	if on == visible:
		return
	visible = on
	if on and not _first_show_reported:
		_first_show_reported = true
		_report_first_show()


## Prints the longest of the next 3 frame gaps after the first real bar appears (browser console), to show
## whether the shader compile still causes a hitch.
func _report_first_show() -> void:
	var tree := get_tree()
	var last: int = Time.get_ticks_usec()
	var worst: int = 0
	for i: int in 3:
		await tree.process_frame
		var now: int = Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
	print("HealthBar first show: worst frame %.1f ms (warm-up done: %s)" % [worst / 1000.0, "yes" if warmed_up else "no"])
