class_name TargetRing
extends Node3D
## Red ground marker under the Tab target: a semi-transparent filled disc plus a brighter thin rim.
## Sized to the mob's collision radius x RADIUS_FACTOR; lies HEIGHT above the ground under the mob (clear of the
## grass-patch top at 0.07 m, so no z-fighting), depth-tested so the creature hides its far side. Shown only for a
## living, non-evading target.
## The disc breathes very slowly (alpha 0.34-0.46 over 3 s); Reduced effects keeps it static.
## Shared static materials; per frame only a transform write and one material alpha.

## The rim is depth-tested like the disc: drawn without, its far edge crossed the creature's head.
const RIM_IGNORES_DEPTH: bool = false
const RADIUS_FACTOR: float = 1.6
const HEIGHT: float = 0.08
const DISC_ALPHA: float = 0.40
const DISC_BREATH: float = 0.06
const BREATH_PERIOD: float = 3.0
const RIM_COLOR: Color = Color(1.0, 0.18, 0.12, 0.9)
const DISC_COLOR: Color = Color(0.9, 0.05, 0.05, DISC_ALPHA)

static var _disc_mat: StandardMaterial3D = null
static var _rim_mat: StandardMaterial3D = null
static var _disc_mesh: CylinderMesh = null
static var _rim_mesh: TorusMesh = null

var target: WildMob = null
var disc: MeshInstance3D
var rim: MeshInstance3D
var _time: float = 0.0


static func _make_mat(color: Color, depth_off: bool, priority: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.no_depth_test = depth_off
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = priority
	return mat


static func _ensure_shared() -> void:
	if _disc_mat != null:
		return
	_disc_mat = _make_mat(DISC_COLOR, false, 1)
	_rim_mat = _make_mat(RIM_COLOR, RIM_IGNORES_DEPTH, 2)
	_disc_mesh = CylinderMesh.new()
	_disc_mesh.top_radius = 1.0
	_disc_mesh.bottom_radius = 1.0
	_disc_mesh.height = 0.005
	_disc_mesh.radial_segments = 40
	_disc_mesh.rings = 1
	_rim_mesh = TorusMesh.new()
	_rim_mesh.inner_radius = 0.93
	_rim_mesh.outer_radius = 1.0
	_rim_mesh.rings = 40
	_rim_mesh.ring_segments = 4


func _ready() -> void:
	top_level = true
	_ensure_shared()
	disc = MeshInstance3D.new()
	disc.name = "Disc"
	disc.mesh = _disc_mesh
	disc.material_override = _disc_mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(disc)
	rim = MeshInstance3D.new()
	rim.name = "Rim"
	rim.mesh = _rim_mesh
	rim.material_override = _rim_mat
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.scale = Vector3(1.0, 0.02, 1.0)
	add_child(rim)
	visible = false
	set_process(false)


func radius() -> float:
	return WildMob.COLLISION_RADIUS * RADIUS_FACTOR


func disc_material() -> StandardMaterial3D:
	return _disc_mat


func rim_material() -> StandardMaterial3D:
	return _rim_mat


func set_target(mob: WildMob) -> void:
	target = mob if mob != null and mob.is_hostile_target() else null
	visible = target != null
	set_process(target != null)
	if target != null:
		_follow()


func _follow() -> void:
	# Lies on the slope: a level disc would cut into the hillside.
	var at: Vector3 = target.global_position
	at.y = WorldTerrain.height_at(at.x, at.z)
	var normal: Vector3 = WorldTerrain.normal_at(at.x, at.z)
	var r: float = radius()
	var tilt := Basis(Quaternion(Vector3.UP, normal)) if normal != Vector3.UP else Basis.IDENTITY
	global_transform = Transform3D(tilt * Basis.from_scale(Vector3(r, 1.0, r)), at + normal * HEIGHT)


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target) or not target.is_hostile_target():
		set_target(null)
		return
	_follow()
	var alpha: float = DISC_ALPHA
	if not FxSettings.is_reduced():
		_time = fmod(_time + delta, BREATH_PERIOD)
		alpha += DISC_BREATH * sin(_time / BREATH_PERIOD * TAU)
	if not is_equal_approx(_disc_mat.albedo_color.a, alpha):
		_disc_mat.albedo_color.a = alpha
