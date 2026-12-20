class_name CombatText
extends Node3D
## Floating combat text: a fixed pool of CombatConfig.TEXT_POOL billboard Label3Ds (no per-hit allocation).
## Each rises 1.2 m over 1 s and fades out; no flashing. A crit is larger with one scale pulse, which
## Reduced effects removes. When every label is busy the oldest one is reused.

const RISE: float = 1.2
const LIFE: float = 1.0
const COLORS: Dictionary = {
	WorldCombat.Kind.DAMAGE_OUT: Color(1.0, 0.95, 0.55),
	WorldCombat.Kind.DAMAGE_IN: Color(1.0, 0.4, 0.35),
	WorldCombat.Kind.MISS: Color(0.8, 0.8, 0.85),
	WorldCombat.Kind.INFO: Color(0.75, 0.9, 1.0),
	WorldCombat.Kind.REWARD: Color(1.0, 0.85, 0.4),
	WorldCombat.Kind.HEAL: Color(0.45, 1.0, 0.5),
}

var _labels: Array[Label3D] = []
var _age: PackedFloat32Array = PackedFloat32Array()
var _origin: PackedVector3Array = PackedVector3Array()
var _crit: Array[bool] = []
var _next: int = 0


func _ready() -> void:
	top_level = true
	for i: int in CombatConfig.TEXT_POOL:
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.pixel_size = 0.0012
		label.font_size = 28
		label.outline_size = 8
		label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
		label.render_priority = 10
		label.visible = false
		add_child(label)
		_labels.append(label)
	_age.resize(CombatConfig.TEXT_POOL)
	_age.fill(LIFE)
	_origin.resize(CombatConfig.TEXT_POOL)
	_crit.resize(CombatConfig.TEXT_POOL)
	_crit.fill(false)
	set_process(false)


func show_text(pos: Vector3, text: String, kind: int, crit: bool = false) -> void:
	var i: int = _next
	_next = (_next + 1) % _labels.size()
	var label: Label3D = _labels[i]
	label.text = text + ("!" if crit else "")
	label.modulate = COLORS.get(kind, Color.WHITE)
	label.font_size = 40 if crit else 28
	label.scale = Vector3.ONE
	label.global_position = pos
	label.visible = true
	_origin[i] = pos + Vector3(randf_range(-0.3, 0.3), 0.0, randf_range(-0.3, 0.3))
	_age[i] = 0.0
	_crit[i] = crit and not FxSettings.is_reduced()
	set_process(true)


func active_count() -> int:
	var n: int = 0
	for label: Label3D in _labels:
		if label.visible:
			n += 1
	return n


func _process(delta: float) -> void:
	var any: bool = false
	for i: int in _labels.size():
		if _age[i] >= LIFE:
			continue
		_age[i] += delta
		var label: Label3D = _labels[i]
		if _age[i] >= LIFE:
			label.visible = false
			continue
		any = true
		var t: float = _age[i] / LIFE
		label.global_position = _origin[i] + Vector3.UP * (RISE * t)
		label.modulate.a = 1.0 - smoothstep(0.5, 1.0, t)
		if _crit[i]:
			label.scale = Vector3.ONE * (1.0 + 0.35 * sin(minf(t / 0.25, 1.0) * PI))
	if not any:
		set_process(false)
