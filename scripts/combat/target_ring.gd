class_name TargetRing
extends MeshInstance3D
## A flat ring on the ground under the current target, coloured by how hostile it is (red when it is fighting
## you, yellow otherwise). One shared unshaded material; hidden when there is no target. Steady (no pulsing).

const HOSTILE: Color = Color(1.0, 0.3, 0.25, 0.85)
const NEUTRAL: Color = Color(1.0, 0.85, 0.3, 0.85)

var target: WildMob = null
var _mat := StandardMaterial3D.new()


func _ready() -> void:
	top_level = true
	var torus := TorusMesh.new()
	torus.inner_radius = 0.75
	torus.outer_radius = 0.9
	torus.rings = 24
	torus.ring_segments = 4
	mesh = torus
	scale = Vector3(1.0, 0.05, 1.0)
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.no_depth_test = false
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


func set_target(mob: WildMob) -> void:
	target = mob
	visible = mob != null
	set_process(mob != null)


func _process(_delta: float) -> void:
	if target == null or not is_instance_valid(target) or not target.is_alive():
		set_target(null)
		return
	global_position = target.global_position + Vector3.UP * 0.05
	var colour: Color = HOSTILE if target.is_engaged() else NEUTRAL
	if _mat.albedo_color != colour:
		_mat.albedo_color = colour
