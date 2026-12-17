class_name SlotReels3D
extends SubViewportContainer
## Three 3D reel drums in their own SubViewport (own World3D, transparent background), shown inside
## SlotMachineUI, with a marquee of bulbs, a pull lever, a win light and spark emitters.
## Purely visual: spin_to() animates the drums onto a result that SlotMachineLogic already rolled,
## so the outcome never depends on the animation (teasing included).
##
## Geometry: each drum spins around +X. Face i (one per SlotMachineLogic.Symbol) sits at angle
## i * FACE_STEP; drum angle == face angle puts that face on the payline, facing the camera (+Z).
## Faces show a 3D symbol (SlotSymbols) under a ModelSlot "slot_symbol_<id>", or a text label as fallback.
## A ModelSlot (asset_id "slot_drum") on each drum can swap the primitives for a real model later.
##
## Effects respect FxSettings.is_reduced(): no sparks, steady lights instead of chases and flashes.
## Spark counts are capped: SPARKS_PER_REEL per reel emitter + COIN_SHOWER, at most MAX_SPARKS live.

signal reel_stopped(index: int)

const VIEW_SIZE: Vector2i = Vector2i(620, 210)
const FACE_STEP: float = TAU / 6.0
const RADIUS: float = 0.6
const DRUM_SPACING: float = 1.08
const SPIN_SPEED: float = 15.0  # rad/s while spinning freely
const SETTLE_TIME: float = 0.45  # ease-out (with a small overshoot) onto the target face
const TICK_INTERVAL: float = 0.04  # reel_tick rate limit (25/s)
const TICK_PITCH: float = 1.5
const COLOR_GLOW_OFF: float = 0.0

const LEVER_X: float = DRUM_SPACING * 1.5 + 0.72
const LEVER_PULL: float = deg_to_rad(65.0)
const BULBS_PER_ROW: int = 10
const BULB_Y: float = 0.8
## Marquee phase swaps per second, per mode. Each bulb flashes at half this rate, so never above 3 Hz.
const CHASE_RATES: Dictionary = {&"idle": 1.2, &"spin": 2.5, &"tease": 3.0, &"win": 3.0, &"jackpot": 3.0}
const LIGHT_PULSE: float = 0.34  # one win-light flash (on + off), about 2.9 per second

const SPARKS_PER_REEL: int = 24
const COIN_SHOWER: int = 60
const MAX_SPARKS: int = SPARKS_PER_REEL * 3 + COIN_SHOWER
const SPARK_LIFETIME: float = 0.9
const COIN_LIFETIME: float = 1.5
## How long celebrate() runs per result kind (seconds).
const CELEBRATION_TIME: Dictionary = {&"loss": 0.0, &"pair": 1.0, &"triple": 1.4, &"jackpot": 2.0}

const COLOR_WARM: Color = Color(1.0, 0.85, 0.55)
const COLOR_GOLD: Color = Color(1.0, 0.75, 0.2)
const COLOR_RED: Color = Color(1.0, 0.25, 0.15)

var _viewport: SubViewport
var _drums: Array[Node3D] = []
var _angles: Array[float] = [0.0, 0.0, 0.0]
var _last_face: Array[int] = [0, 0, 0]
var _face_materials: Array = []  # [drum][face] -> StandardMaterial3D
var _glow_tweens: Array[Tween] = []
var _spin_tweens: Array[Tween] = []
var _tick_pitch: float = TICK_PITCH
var _uses_shapes: bool = false

var _lever_pivot: Node3D
var _lever_tween: Tween
var _bulb_mats: Array[StandardMaterial3D] = []  # two groups, alternating bulbs
var _marquee_mode: StringName = &"idle"
var _tease_level: int = 0
var _chase_t: float = 0.0
var _chase_phase: bool = false
var _win_light: OmniLight3D
var _light_tween: Tween
var _celebration: Tween
var _reel_sparks: Array[CPUParticles3D] = []
var _coins: CPUParticles3D
var _spark_until: Dictionary = {}  # CPUParticles3D -> ticks_msec / 1000 when its last particle dies
var _warmed_up: bool = false
var _warming: bool = false


## Builds the viewport, camera, light, drums, payline, marquee, lever and emitters. Returns false if
## anything failed (SlotMachineUI then falls back to its 2D label reels).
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
	set_process(false)

	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.7, 0.65)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	_viewport.add_child(env)

	var cam := Camera3D.new()
	cam.position = Vector3(0.28, 0.0, 3.3)
	cam.fov = 32.0
	_viewport.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-25.0, 15.0, 0.0)
	light.light_energy = 1.1
	_viewport.add_child(light)
	_win_light = OmniLight3D.new()
	_win_light.name = "WinLight"
	_win_light.position = Vector3(0.0, 0.3, 1.4)
	_win_light.omni_range = 3.5
	_win_light.light_energy = 0.0
	_win_light.light_color = COLOR_GOLD
	_viewport.add_child(_win_light)

	_uses_shapes = not SlotSymbols.force_text
	for i: int in SlotMachineLogic.REEL_COUNT:
		var drum := _make_drum(i)
		drum.position.x = (float(i) - 1.0) * DRUM_SPACING
		_viewport.add_child(drum)
		_drums.append(drum)
		_set_angle(_angles[i], i)
	_viewport.add_child(_make_payline())
	_viewport.add_child(_make_marquee())
	_viewport.add_child(_make_lever())
	for i: int in SlotMachineLogic.REEL_COUNT:
		var sparks := _make_emitter(SPARKS_PER_REEL, SPARK_LIFETIME, _spark_material())
		sparks.name = "Sparks%d" % i
		sparks.position = Vector3((float(i) - 1.0) * DRUM_SPACING, 0.0, RADIUS + 0.15)
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		sparks.emission_box_extents = Vector3(0.4, 0.28, 0.05)
		sparks.direction = Vector3(0.0, 1.0, 0.4)
		sparks.spread = 55.0
		sparks.initial_velocity_min = 1.4
		sparks.initial_velocity_max = 2.8
		sparks.gravity = Vector3(0.0, -5.0, 0.0)
		_viewport.add_child(sparks)
		_reel_sparks.append(sparks)
	_coins = _make_emitter(COIN_SHOWER, COIN_LIFETIME, _coin_material())
	_coins.name = "CoinShower"
	_coins.position = Vector3(0.0, 1.15, 0.5)
	_coins.explosiveness = 0.55
	_coins.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_coins.emission_box_extents = Vector3(1.7, 0.05, 0.2)
	_coins.direction = Vector3(0.0, -1.0, 0.0)
	_coins.spread = 15.0
	_coins.initial_velocity_min = 0.5
	_coins.initial_velocity_max = 1.2
	_coins.gravity = Vector3(0.0, -3.5, 0.0)
	_viewport.add_child(_coins)
	_apply_marquee()
	return _drums.size() == SlotMachineLogic.REEL_COUNT and _viewport != null


## Renders (and animates the marquee) every frame while `active` (slot UI open); otherwise the
## SubViewport does not redraw at all.
func set_active(active: bool) -> void:
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	set_process(active)
	_apply_marquee()
	if active and not _warmed_up:
		_warm_up()


## True once the first open has drawn every effect once (see _warm_up()).
func is_warmed_up() -> bool:
	return _warmed_up


## The WebGL (Compatibility) renderer compiles a shader the first time it is drawn, which stalled the first
## jackpot by ~120 ms in the browser. On the first open, draw every spark emitter (fully transparent) and the
## win light (at a glimmer) for a few frames, so those shaders compile while the menu opens instead.
func _warm_up() -> void:
	_warmed_up = true
	_warming = true
	_win_light.light_energy = 0.002
	for p: CPUParticles3D in _all_emitters():
		p.one_shot = true
		p.color = Color(1.0, 1.0, 1.0, 0.0)
		p.restart()
		p.emitting = true
	for n: int in 3:
		await get_tree().process_frame
	if _warming:  # a spin or celebration started meanwhile: it already reset the effects
		stop_fx()
	_warming = false


func is_active() -> bool:
	return _viewport != null and _viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS


## True when the faces show 3D symbol shapes, false when they show the text fallback.
func uses_symbol_shapes() -> bool:
	return _uses_shapes


## Shows `symbols` at once (no animation).
func show_symbols(symbols: Array[int]) -> void:
	for i: int in mini(symbols.size(), _drums.size()):
		_angles[i] = face_angle(symbols[i])
		_last_face[i] = symbols[i]
		_apply_angle(i)


## Animates every drum onto `symbols`, stopping at `stop_times` (seconds; divided by `speed`).
## With `tease` > 0 the last drum spins freely only until the one before it stops, then slows down
## gradually over the rest of its time (marquee chases faster, ticks rise in pitch, sparks if allowed).
## Returns when the last drum has stopped. The final angle is snapped exactly onto the face.
func spin_to(symbols: Array[int], stop_times: Array[float], speed: float = 1.0, tease: int = 0) -> void:
	_warming = false
	clear_glow()
	stop_fx()
	for t: Tween in _spin_tweens:
		if t != null and t.is_valid():
			t.kill()
	_spin_tweens.clear()
	_set_marquee(&"spin")
	var last: Tween = null
	var last_index: int = _drums.size() - 1
	for i: int in _drums.size():
		var start: float = fposmod(_angles[i], TAU)
		_angles[i] = start
		var total: float = maxf(stop_times[i] / speed, 0.05)
		var target: float = face_angle(symbols[i])
		var tween := create_tween()
		if tease > 0 and i == last_index and i > 0:
			var free_time: float = clampf(stop_times[i - 1] / speed, 0.02, total * 0.8)
			var slow_time: float = total - free_time
			var free_end: float = start + SPIN_SPEED * free_time
			# Cubic ease-out starts at 3x its average speed: aim for SPIN_SPEED at the hand-over.
			var ideal: float = free_end + SPIN_SPEED * slow_time / 3.0
			target += roundf((ideal - target) / TAU) * TAU
			if target < free_end + 0.1:
				target += TAU
			tween.tween_method(_set_angle.bind(i), start, free_end, free_time)
			tween.tween_callback(_start_tease.bind(tease))
			tween.tween_method(_set_tease_angle.bind(i, free_end, target), 0.0, 1.0, slow_time)
		else:
			var settle: float = minf(SETTLE_TIME / speed, total * 0.6)
			var free_time: float = total - settle
			var free_end: float = start + SPIN_SPEED * free_time
			# Smallest target on symbol i's face that leaves room for the settle swing.
			var min_target: float = free_end + SPIN_SPEED * settle * 0.35
			target += ceilf((min_target - target) / TAU) * TAU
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


## Pulses the payline faces of `drum_indices` (winning reels). Reduced effects: a steady glow instead.
func glow(drum_indices: Array[int], color: Color = Color(1.0, 0.85, 0.3)) -> void:
	clear_glow()
	var shown := displayed_symbols()
	for i: int in drum_indices:
		var mat: StandardMaterial3D = _face_materials[i][shown[i]]
		mat.emission = color
		var tween := create_tween()
		if FxSettings.is_reduced():
			tween.tween_property(mat, "emission_energy_multiplier", 1.2, 0.3)
			tween.tween_interval(1.3)
		else:
			tween.set_loops(4)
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


## Swings the in-menu lever down and back (the spin itself does not wait for it).
func pull_lever() -> void:
	if _lever_pivot == null:
		return
	if _lever_tween != null and _lever_tween.is_valid():
		_lever_tween.kill()
	_lever_tween = create_tween()
	_lever_tween.tween_property(_lever_pivot, "rotation:x", LEVER_PULL, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_lever_tween.tween_property(_lever_pivot, "rotation:x", 0.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func get_lever_angle() -> float:
	return _lever_pivot.rotation.x if _lever_pivot != null else 0.0


## Win feedback for a finished spin: face glow on `winners`, sparks, the win light and a marquee flash,
## scaled by `kind` (&"loss", &"pair", &"triple", &"jackpot"). Returns how long it runs (seconds).
func celebrate(kind: StringName, winners: Array[int], color: Color) -> float:
	_warming = false
	stop_fx()
	if not winners.is_empty():
		glow(winners, color)
	var duration: float = float(CELEBRATION_TIME.get(kind, 0.0))
	if duration <= 0.0:
		_set_marquee(&"idle")
		return 0.0
	var reduced: bool = FxSettings.is_reduced()
	_set_marquee(&"jackpot" if kind == &"jackpot" else &"win")
	var spark_color: Color = COLOR_GOLD
	match kind:
		&"pair":
			_flash_light(COLOR_GOLD, COLOR_GOLD, 2, reduced)
		&"triple":
			_flash_light(COLOR_GOLD, COLOR_WARM, 3, reduced)
		&"jackpot":
			_flash_light(COLOR_RED, COLOR_GOLD, 6, reduced)
			spark_color = Color(1.0, 0.85, 0.45)
	if not reduced:
		for i: int in winners:
			_burst(_reel_sparks[i], spark_color)
		if kind == &"jackpot":
			_burst(_coins, Color.WHITE)
	_celebration = create_tween()
	_celebration.tween_interval(duration)
	_celebration.tween_callback(_end_celebration)
	return duration


## Stops every effect at once: sparks cleared, win light off, celebration over, marquee idle.
func stop_fx() -> void:
	for t: Tween in [_celebration, _light_tween]:
		if t != null and t.is_valid():
			t.kill()
	_celebration = null
	_light_tween = null
	if _win_light != null:
		_win_light.light_energy = 0.0
	for p: CPUParticles3D in _all_emitters():
		p.emitting = false
		p.restart()
		p.emitting = false
	_spark_until.clear()
	_tease_level = 0
	_tick_pitch = TICK_PITCH
	_set_marquee(&"idle")


## True when no sparks are alive, the win light is off and no celebration or tease is running.
func is_fx_idle() -> bool:
	var celebrating: bool = _celebration != null and _celebration.is_valid() and _celebration.is_running()
	var lit: bool = _win_light != null and _win_light.light_energy > 0.001
	return live_sparks() == 0 and not celebrating and not lit and _tease_level == 0


## Upper bound on sparks alive right now (an emitter counts fully from its burst until its last particle dies).
func live_sparks() -> int:
	var now: float = Time.get_ticks_msec() / 1000.0
	var total: int = 0
	for p: CPUParticles3D in _spark_until:
		if p.emitting or now < float(_spark_until[p]):
			total += p.amount
	return total


## Sum of every emitter's particle budget (must stay <= MAX_SPARKS).
func spark_capacity() -> int:
	var total: int = 0
	for p: CPUParticles3D in _all_emitters():
		total += p.amount
	return total


func get_marquee_mode() -> StringName:
	return _marquee_mode


func get_win_light_energy() -> float:
	return _win_light.light_energy if _win_light != null else 0.0


## Spins `count` random results through spin_to() (with the same teasing as real spins) and checks every
## landing. Visual only: no bet, no payout. Returns the mismatch descriptions (empty = all landed).
func run_landing_test(count: int, speed: float = 20.0) -> Array[String]:
	var mismatches: Array[String] = []
	for n: int in count:
		var result := SlotMachineLogic.spin(10)
		await spin_to(result.reels, SlotMachineUI.stop_times_for(result.reels), speed, SlotMachineUI.tease_level(result.reels))
		var shown := displayed_symbols()
		if shown != result.reels:
			mismatches.append("spin %d: expected %s, shown %s" % [n + 1, str(result.reels), str(shown)])
	stop_fx()
	return mismatches


# --- Internals: spinning ------------------------------------------------------

func _set_angle(angle: float, index: int) -> void:
	_angles[index] = angle
	_apply_angle(index)
	var face: int = posmod(roundi(angle / FACE_STEP), SlotMachineLogic.SYMBOL_COUNT)
	if face != _last_face[index]:
		_last_face[index] = face
		AudioManager.play_sfx_limited(&"reel_tick", TICK_INTERVAL, -14.0, _tick_pitch)


## Teased drum: cubic ease-out from `from` to `to` over t = 0..1; the ticks rise in pitch as it slows.
func _set_tease_angle(t: float, index: int, from: float, to: float) -> void:
	_tick_pitch = lerpf(1.3, 2.2, t)
	_set_angle(lerpf(from, to, 1.0 - pow(1.0 - t, 3.0)), index)


func _apply_angle(index: int) -> void:
	_drums[index].rotation.x = _angles[index]


func _on_drum_stopped(index: int, symbol: int) -> void:
	_angles[index] = face_angle(symbol)  # snap exactly (no float drift)
	_last_face[index] = symbol
	_apply_angle(index)
	AudioManager.play_sfx(&"reel_stop", -6.0, 0.95 + 0.05 * index)
	if index == _drums.size() - 1 and _tease_level > 0:
		_tease_level = 0
		_tick_pitch = TICK_PITCH
		var sparks: CPUParticles3D = _reel_sparks[index]
		if sparks.emitting:
			sparks.emitting = false
			_spark_until[sparks] = Time.get_ticks_msec() / 1000.0 + sparks.lifetime
		_set_marquee(&"spin")
	reel_stopped.emit(index)


func _start_tease(level: int) -> void:
	_tease_level = level
	_set_marquee(&"tease")
	if FxSettings.is_reduced():
		return
	var sparks: CPUParticles3D = _reel_sparks[_reel_sparks.size() - 1]
	sparks.one_shot = false
	sparks.explosiveness = 0.0
	sparks.color = COLOR_GOLD if level >= 2 else COLOR_WARM
	sparks.emitting = true
	_spark_until[sparks] = INF


func _end_celebration() -> void:
	_celebration = null
	_set_marquee(&"idle")


# --- Internals: effects -------------------------------------------------------

func _process(delta: float) -> void:
	if FxSettings.is_reduced():
		return
	_chase_t += delta * float(CHASE_RATES.get(_marquee_mode, 1.2))
	if _chase_t >= 1.0:
		_chase_t = fmod(_chase_t, 1.0)
		_chase_phase = not _chase_phase
		_apply_marquee()


func _set_marquee(mode: StringName) -> void:
	if mode == _marquee_mode:
		return
	_marquee_mode = mode
	_chase_t = 0.0
	_apply_marquee()


## Lights the two bulb groups for the current mode and chase phase (steady when reduced).
func _apply_marquee() -> void:
	if _bulb_mats.size() < 2:
		return
	var color_a: Color = COLOR_WARM
	var color_b: Color = COLOR_WARM
	var hi: float = 1.8
	match _marquee_mode:
		&"tease":
			color_a = COLOR_GOLD
			color_b = COLOR_GOLD
			hi = 3.0 if _tease_level < 2 else 4.0
		&"win":
			color_a = COLOR_GOLD
			color_b = COLOR_WARM
			hi = 3.0
		&"jackpot":
			color_a = COLOR_RED
			color_b = COLOR_GOLD
			hi = 4.0
	var reduced: bool = FxSettings.is_reduced()
	for g: int in 2:
		var mat: StandardMaterial3D = _bulb_mats[g]
		var color: Color = color_a if g == 0 else color_b
		mat.albedo_color = color
		mat.emission = color
		var lit: bool = (g == 0) == _chase_phase
		mat.emission_energy_multiplier = hi * 0.6 if reduced else (hi if lit else 0.25)


## `pulses` on/off flashes of the win light alternating `a` and `b`; reduced: one soft glow and fade.
func _flash_light(a: Color, b: Color, pulses: int, reduced: bool) -> void:
	if _light_tween != null and _light_tween.is_valid():
		_light_tween.kill()
	_light_tween = create_tween()
	if reduced:
		_win_light.light_color = a
		_light_tween.tween_property(_win_light, "light_energy", 0.8, 0.4)
		_light_tween.tween_property(_win_light, "light_energy", 0.0, 0.8)
		return
	for n: int in pulses:
		_light_tween.tween_callback(_set_light_color.bind(a if n % 2 == 0 else b))
		_light_tween.tween_property(_win_light, "light_energy", 2.5, LIGHT_PULSE * 0.4)
		_light_tween.tween_property(_win_light, "light_energy", 0.0, LIGHT_PULSE * 0.6)


func _set_light_color(color: Color) -> void:
	_win_light.light_color = color


func _burst(p: CPUParticles3D, color: Color) -> void:
	p.one_shot = true
	p.explosiveness = 0.85 if p != _coins else 0.55
	p.color = color
	p.restart()
	p.emitting = true
	_spark_until[p] = Time.get_ticks_msec() / 1000.0 + p.lifetime


func _all_emitters() -> Array[CPUParticles3D]:
	var out: Array[CPUParticles3D] = _reel_sparks.duplicate()
	if _coins != null:
		out.append(_coins)
	return out


func _make_emitter(amount: int, lifetime: float, mat: StandardMaterial3D) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.85
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	quad.material = mat
	p.mesh = quad
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.2))
	p.scale_amount_curve = shrink
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.7, Color.WHITE)
	p.color_ramp = fade
	return p


## Soft round glow (sparks).
func _spark_material() -> StandardMaterial3D:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 0.95, 1.0))
	g.set_color(1, Color(1.0, 0.8, 0.3, 0.0))
	g.add_point(0.35, Color(1.0, 0.9, 0.55, 0.85))
	return _particle_material(g)


## Hard-edged gold disc with a darker rim (coins).
func _coin_material() -> StandardMaterial3D:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	g.set_color(1, Color(0.6, 0.35, 0.05, 0.0))
	g.add_point(0.6, Color(1.0, 0.75, 0.15, 1.0))
	g.add_point(0.82, Color(0.65, 0.4, 0.05, 1.0))
	g.add_point(0.9, Color(0.6, 0.35, 0.05, 0.0))
	return _particle_material(g)


func _particle_material(gradient: Gradient) -> StandardMaterial3D:
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 32
	tex.height = 32
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	return m


# --- Internals: building ------------------------------------------------------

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
		var tint: Color = SlotMachineLogic.COLORS[sym]
		# Symbol shapes read best on a pale face tinted with their colour; text needs the dark face.
		mat.albedo_color = tint.lerp(Color(0.97, 0.94, 0.86), 0.78) if _uses_shapes else tint.darkened(0.15)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.85, 0.3)
		mat.emission_energy_multiplier = COLOR_GLOW_OFF
		panel.material_override = mat
		face.add_child(panel)
		var shape: Node3D = SlotSymbols.build(sym) if _uses_shapes else null
		if shape != null:
			shape.position.z = 0.03
			face.add_child(shape)
			var symbol_slot := ModelSlot.new()
			symbol_slot.name = "SymbolSlot"
			symbol_slot.asset_id = StringName("slot_symbol_" + SlotSymbols.symbol_id(sym))
			symbol_slot.placeholder_names = PackedStringArray([shape.name])
			face.add_child(symbol_slot)
		else:
			_uses_shapes = false
			mat.albedo_color = tint.darkened(0.15)
			face.add_child(_make_label(sym))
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


func _make_label(sym: int) -> Label3D:
	var label := Label3D.new()
	label.name = "Label"
	label.text = SlotMachineLogic.LABELS[sym]
	label.font_size = 56
	label.pixel_size = 0.0042
	label.outline_size = 10
	label.modulate = Color.WHITE
	label.outline_modulate = Color(0.08, 0.04, 0.02)
	label.position.z = 0.03
	return label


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


## Two rails of bulbs above and below the reels; neighbouring bulbs belong to alternating groups.
func _make_marquee() -> Node3D:
	var root := Node3D.new()
	root.name = "Marquee"
	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.35, 0.08, 0.06)
	rail_mat.metallic = 0.4
	rail_mat.roughness = 0.5
	for g: int in 2:
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		m.roughness = 0.3
		_bulb_mats.append(m)
	var bulb := SphereMesh.new()
	bulb.radius = 0.045
	bulb.height = 0.09
	bulb.radial_segments = 8
	bulb.rings = 4
	var width: float = DRUM_SPACING * 3.0 + 0.4
	for y: float in [BULB_Y, -BULB_Y]:
		var rail := MeshInstance3D.new()
		var rail_box := BoxMesh.new()
		rail_box.size = Vector3(width + 0.2, 0.1, 0.05)
		rail.mesh = rail_box
		rail.material_override = rail_mat
		rail.position = Vector3(0.0, y, 0.3)
		root.add_child(rail)
		for n: int in BULBS_PER_ROW:
			var b := MeshInstance3D.new()
			b.mesh = bulb
			b.material_override = _bulb_mats[n % 2]
			b.position = Vector3(-width / 2.0 + width * (float(n) + 0.5) / float(BULBS_PER_ROW), y, 0.35)
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(b)
	return root


## A lever on the right: base box, arm and red knob under a pivot that swings toward the camera.
func _make_lever() -> Node3D:
	var root := Node3D.new()
	root.name = "Lever"
	root.position = Vector3(LEVER_X, -0.3, 0.0)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.55, 0.55, 0.6)
	metal.metallic = 0.8
	metal.roughness = 0.35
	var knob_mat := StandardMaterial3D.new()
	knob_mat.albedo_color = Color(0.85, 0.1, 0.12)
	knob_mat.roughness = 0.3
	var base := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(0.22, 0.3, 0.22)
	base.mesh = base_box
	base.material_override = metal
	root.add_child(base)
	_lever_pivot = Node3D.new()
	_lever_pivot.name = "Pivot"
	root.add_child(_lever_pivot)
	var arm := MeshInstance3D.new()
	var arm_mesh := CylinderMesh.new()
	arm_mesh.top_radius = 0.035
	arm_mesh.bottom_radius = 0.035
	arm_mesh.height = 0.75
	arm_mesh.radial_segments = 8
	arm.mesh = arm_mesh
	arm.material_override = metal
	arm.position.y = 0.375
	_lever_pivot.add_child(arm)
	var knob := MeshInstance3D.new()
	var knob_mesh := SphereMesh.new()
	knob_mesh.radius = 0.1
	knob_mesh.height = 0.2
	knob_mesh.radial_segments = 12
	knob_mesh.rings = 6
	knob.mesh = knob_mesh
	knob.material_override = knob_mat
	knob.position.y = 0.78
	_lever_pivot.add_child(knob)
	return root
