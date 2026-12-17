class_name SlotReels3D
extends SubViewportContainer
## Three 3D reel drums in their own SubViewport (own World3D, transparent background), shown inside
## SlotMachineUI. Purely visual: spin_to() animates the drums onto a result that SlotMachineLogic
## already rolled, so the outcome never depends on the animation.
##
## Geometry: each drum spins around +X. Face i (one per SlotMachineLogic.Symbol) sits at angle
## i * FACE_STEP; drum angle == face angle puts that face on the payline, facing the camera (+Z).
## A ModelSlot (asset_id "slot_drum") on each drum can swap the primitives for a real model later.

signal reel_stopped(index: int)

const VIEW_SIZE: Vector2i = Vector2i(500, 210)
const FACE_STEP: float = TAU / 6.0
const RADIUS: float = 0.6
const DRUM_SPACING: float = 1.08
const SPIN_SPEED: float = 15.0  # rad/s while spinning freely
const SETTLE_TIME: float = 0.45  # ease-out (with a small overshoot) onto the target face
const TICK_INTERVAL: float = 0.04  # reel_tick rate limit (25/s)
const COLOR_GLOW_OFF: float = 0.0

var _viewport: SubViewport
var _drums: Array[Node3D] = []
var _angles: Array[float] = [0.0, 0.0, 0.0]
var _last_face: Array[int] = [0, 0, 0]
var _face_materials: Array = []  # [drum][face] -> StandardMaterial3D
var _glow_tweens: Array[Tween] = []
var _spin_tweens: Array[Tween] = []


## Builds the viewport, camera, light, drums and payline. Returns false if anything failed
## (SlotMachineUI then falls back to its 2D label reels).
func build() -> bool:
	stretch = true
	custom_minimum_size = Vector2(VIEW_SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = SubViewport.new()
	_viewport.size = VIEW_SIZE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED  # SlotMachineUI turns it on while open
	add_child(_viewport)

	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.7, 0.65)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	_viewport.add_child(env)

	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 0.0, 3.3)
	cam.fov = 32.0
	_viewport.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-25.0, 15.0, 0.0)
	light.light_energy = 1.1
	_viewport.add_child(light)

	for i: int in SlotMachineLogic.REEL_COUNT:
		var drum := _make_drum(i)
		drum.position.x = (float(i) - 1.0) * DRUM_SPACING
		_viewport.add_child(drum)
		_drums.append(drum)
		_set_angle(_angles[i], i)
	_viewport.add_child(_make_payline())
	return _drums.size() == SlotMachineLogic.REEL_COUNT and _viewport != null


## Renders every frame while `active` (slot UI open); otherwise the SubViewport does not redraw at all.
func set_active(active: bool) -> void:
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED


func is_active() -> bool:
	return _viewport != null and _viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS


## Shows `symbols` at once (no animation).
func show_symbols(symbols: Array[int]) -> void:
	for i: int in mini(symbols.size(), _drums.size()):
		_angles[i] = face_angle(symbols[i])
		_last_face[i] = symbols[i]
		_apply_angle(i)


## Animates every drum onto `symbols`, stopping at `stop_times` (seconds; divided by `speed`).
## Returns when the last drum has stopped. The final angle is snapped exactly onto the face.
func spin_to(symbols: Array[int], stop_times: Array[float], speed: float = 1.0) -> void:
	clear_glow()
	for t: Tween in _spin_tweens:
		if t != null and t.is_valid():
			t.kill()
	_spin_tweens.clear()
	var last: Tween = null
	for i: int in _drums.size():
		var start: float = fposmod(_angles[i], TAU)
		_angles[i] = start
		var total: float = maxf(stop_times[i] / speed, 0.05)
		var settle: float = minf(SETTLE_TIME / speed, total * 0.6)
		var free_time: float = total - settle
		var free_end: float = start + SPIN_SPEED * free_time
		# Smallest target on symbol i's face that leaves room for the settle swing.
		var target: float = face_angle(symbols[i])
		var min_target: float = free_end + SPIN_SPEED * settle * 0.35
		target += ceilf((min_target - target) / TAU) * TAU
		var tween := create_tween()
		tween.tween_method(_set_angle.bind(i), start, free_end, free_time)
		tween.tween_method(_set_angle.bind(i), free_end, target, settle).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_callback(_on_drum_stopped.bind(i, symbols[i]))
		_spin_tweens.append(tween)
		last = tween
	if last != null:
		await last.finished


## The symbol each drum currently shows on the payline (face whose normal points most at the camera).
func displayed_symbols() -> Array[int]:
	var out: Array[int] = []
	for i: int in _drums.size():
		var best: int = 0
		var best_dot: float = -2.0
		for face: int in SlotMachineLogic.SYMBOL_COUNT:
			var d: float = cos(face_angle(face) - _angles[i])
			if d > best_dot:
				best_dot = d
				best = face
		out.append(best)
	return out


static func face_angle(symbol: int) -> float:
	return float(symbol) * FACE_STEP


## Pulses the payline faces of `drum_indices` (winning reels).
func glow(drum_indices: Array[int], color: Color = Color(1.0, 0.85, 0.3)) -> void:
	clear_glow()
	for i: int in drum_indices:
		var face: int = displayed_symbols()[i]
		var mat: StandardMaterial3D = _face_materials[i][face]
		mat.emission = color
		var tween := create_tween().set_loops(4)
		tween.tween_property(mat, "emission_energy_multiplier", 2.2, 0.22)
		tween.tween_property(mat, "emission_energy_multiplier", COLOR_GLOW_OFF, 0.22)
		_glow_tweens.append(tween)


func clear_glow() -> void:
	for t: Tween in _glow_tweens:
		if t != null and t.is_valid():
			t.kill()
	_glow_tweens.clear()
	for drum_mats: Array in _face_materials:
		for mat: StandardMaterial3D in drum_mats:
			mat.emission_energy_multiplier = COLOR_GLOW_OFF


func is_glowing() -> bool:
	return _glow_tweens.any(func(t: Tween) -> bool: return t != null and t.is_valid() and t.is_running())


## Spins `count` random results through spin_to() and checks every landing. Visual only: no bet,
## no payout. Returns the mismatch descriptions (empty = all landed).
func run_landing_test(count: int, speed: float = 20.0) -> Array[String]:
	var mismatches: Array[String] = []
	for n: int in count:
		var result := SlotMachineLogic.spin(10)
		await spin_to(result.reels, SlotMachineUI.REEL_STOP_TIMES, speed)
		var shown := displayed_symbols()
		if shown != result.reels:
			mismatches.append("spin %d: expected %s, shown %s" % [n + 1, str(result.reels), str(shown)])
	return mismatches


# --- Internals ----------------------------------------------------------------

func _set_angle(angle: float, index: int) -> void:
	_angles[index] = angle
	_apply_angle(index)
	var face: int = posmod(roundi(angle / FACE_STEP), SlotMachineLogic.SYMBOL_COUNT)
	if face != _last_face[index]:
		_last_face[index] = face
		AudioManager.play_sfx_limited(&"reel_tick", TICK_INTERVAL, -14.0, 1.5)


func _apply_angle(index: int) -> void:
	_drums[index].rotation.x = _angles[index]


func _on_drum_stopped(index: int, symbol: int) -> void:
	_angles[index] = face_angle(symbol)  # snap exactly (no float drift)
	_last_face[index] = symbol
	_apply_angle(index)
	AudioManager.play_sfx(&"reel_stop", -6.0, 0.95 + 0.05 * index)
	reel_stopped.emit(index)


func _make_drum(index: int) -> Node3D:
	var drum := Node3D.new()
	drum.name = "Drum%d" % index
	var core := MeshInstance3D.new()
	core.name = "Core"
	var cyl := CylinderMesh.new()
	cyl.top_radius = RADIUS * 0.84
	cyl.bottom_radius = RADIUS * 0.84
	cyl.height = 0.98
	cyl.radial_segments = 12
	core.mesh = cyl
	core.rotation_degrees.z = 90.0
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.12, 0.1, 0.1)
	core.material_override = core_mat
	drum.add_child(core)
	var mats: Array = []
	var placeholders: PackedStringArray = PackedStringArray(["Core"])
	for sym: int in SlotMachineLogic.SYMBOL_COUNT:
		var face := Node3D.new()
		face.name = "Face%d" % sym
		var a: float = face_angle(sym)
		face.position = Vector3(0.0, RADIUS * sin(a), RADIUS * cos(a))
		face.rotation.x = -a
		var panel := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.92, RADIUS * 0.96, 0.05)
		panel.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = (SlotMachineLogic.COLORS[sym] as Color).darkened(0.15)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.85, 0.3)
		mat.emission_energy_multiplier = COLOR_GLOW_OFF
		panel.material_override = mat
		face.add_child(panel)
		var label := Label3D.new()
		label.text = SlotMachineLogic.LABELS[sym]
		label.font_size = 56
		label.pixel_size = 0.0042
		label.outline_size = 10
		label.modulate = Color.WHITE
		label.outline_modulate = Color(0.08, 0.04, 0.02)
		label.position.z = 0.03
		face.add_child(label)
		drum.add_child(face)
		mats.append(mat)
		placeholders.append(face.name)
	_face_materials.append(mats)
	var slot := ModelSlot.new()
	slot.name = "ModelSlot"
	slot.asset_id = &"slot_drum"
	slot.placeholder_names = placeholders
	drum.add_child(slot)
	return drum


func _make_payline() -> Node3D:
	var root := Node3D.new()
	root.name = "Payline"
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.8, 0.25)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.75, 0.2)
	gold.emission_energy_multiplier = 0.6
	var w: float = DRUM_SPACING * 3.0 + 0.12
	var h: float = RADIUS * 1.08
	for spec: Array in [[Vector3(0, h / 2, 0), Vector3(w, 0.04, 0.04)], [Vector3(0, -h / 2, 0), Vector3(w, 0.04, 0.04)],
			[Vector3(-w / 2, 0, 0), Vector3(0.04, h, 0.04)], [Vector3(w / 2, 0, 0), Vector3(0.04, h, 0.04)]]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = spec[1]
		bar.mesh = box
		bar.material_override = gold
		bar.position = spec[0]
		root.add_child(bar)
	for side: float in [-1.0, 1.0]:
		var arrow := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.16, 0.16, 0.04)
		arrow.mesh = prism
		arrow.material_override = gold
		arrow.position = Vector3(side * (w / 2 + 0.1), 0.0, 0.0)
		arrow.rotation_degrees.z = 90.0 * side
		root.add_child(arrow)
	root.position.z = RADIUS + 0.08
	return root
