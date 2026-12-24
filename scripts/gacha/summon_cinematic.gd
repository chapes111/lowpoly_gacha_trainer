class_name SummonCinematic
extends Node3D
## Shrine summon cinematic. Purely visual: GachaUI resolves and saves every pull first, then calls play().
## Nothing here touches tokens, pity or the roster; the only shared state is one GameManager UI lock.
##
## While playing: a dedicated camera at the shrine is current, the Player node, the HUD and GachaUI are hidden, and
## Esc / Space / click are consumed in _input() (before ModalUI or any Control sees them) and skip.
## _finish() is the single, idempotent exit: it restores the camera, Player, HUD, GachaUI and crystal, clears
## every effect and pops the lock exactly once. It runs on completion, skip, the watchdog (duration + margin,
## in case a timeline callback errors and never completes) and when the node leaves the tree.
##
## Staging per tier comes from resources/summon/<tier>.tres (SummonStyle). The timeline is built from Tweens
## (one per track, all scaled by the play speed); sound cues are tween callbacks. The camera follows four
## animated values (_cam_pos, _look, _orbit, _shake) applied in _process().
##
## Reduced effects (FxSettings): each tier is scaled to its reduced_duration, no particles, no shake, and the
## flash is one slower, dimmer fade. The camera move and the creature reveal stay.
##
## Budgets (web build): at most MAX_PARTICLES live particles and MAX_LIGHTS extra lights (flash + beam),
## both invisible when idle. Every flash is one soft pulse, at least MIN_FLASH_GAP seconds apart (< 3 per second).

signal finished
signal skipped

## Extra seconds (at speed 1) the watchdog waits past the planned duration before forcing _finish().
const WATCHDOG_MARGIN: float = 3.0
const MAX_PARTICLES: int = 140
const MAX_LIGHTS: int = 2
const MIN_FLASH_GAP: float = 0.34
const STYLE_DIR: String = "res://resources/summon/"
const CRYSTAL_LIFT: float = 1.0
## Largest dimension of the revealed creature model on the pedestal.
const FIT_SIZE: float = 1.5
const FOV_WIDE: float = 55.0
const FOV_REVEAL: float = 42.0
## Every character the title card can show, drawn once (invisibly) by warm_up().
const WARM_GLYPHS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 -+!%()'."
## x10: the build-up runs at this fraction of its tier's timing, then up to MAX_HIGHLIGHTS Epic/Legendary
## results get HIGHLIGHT_TIME each (lowest tier first, best last). HIGHLIGHT_LEAD keeps the first highlight's
## flash clear of the build-up flash (> MIN_FLASH_GAP).
const X10_BUILDUP: float = 0.6
const MAX_HIGHLIGHTS: int = 3
const HIGHLIGHT_TIME: float = 1.5
const HIGHLIGHT_TIME_REDUCED: float = 1.0
const HIGHLIGHT_LEAD: float = 0.45

## Test hook: when true, play() builds no timeline, so only the watchdog can end the sequence.
var test_stall: bool = false
## Timeline times (seconds, speed 1) of every flash in the current/last sequence.
var flash_log: Array[float] = []
## The last "SummonFX ..." frame report line.
var last_fx_report: String = ""
## The results the current/last x10 highlight reel shows, in display order (empty for single pulls).
var last_highlights: Array[GachaSystem.PullResult] = []

var _shrine: Node3D
var _ui: CanvasLayer
var _crystal: Node3D
var _crystal_light: OmniLight3D
var _cam_start: Marker3D
var _cam_close: Marker3D
var _pedestal: Marker3D

var _camera: Camera3D
var _overlay: CanvasLayer
var _skip_hint: Label
var _flash: ColorRect
var _skip_button: Button
var _title: VBoxContainer
var _title_name: Label
var _title_tier: Label
var _reveal_anim: AnimationPlayer = null
var _stage: Node3D
var _fx: Node3D
var _flash_light: OmniLight3D
var _beam_light: OmniLight3D
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _motes: CPUParticles3D
var _ring: CPUParticles3D
var _vortex: CPUParticles3D
var _burst: CPUParticles3D
var _beam_motes: CPUParticles3D
var _particle_until: Dictionary = {}  # emitter -> seconds when its last particle dies (INF while emitting)
var _styles: Dictionary = {}  # tier -> SummonStyle

var _playing: bool = false
var _lock_held: bool = false
var _run_id: int = 0
var _speed: float = 1.0
var _reduced: bool = false
var _duration: float = 0.0
var _style_name: String = ""
var _tweens: Array[Tween] = []
var _prev_camera: Camera3D = null
var _player: Node3D = null
var _player_was_visible: bool = true
var _ui_was_visible: bool = true
var _hidden_huds: Array[CanvasLayer] = []
var _crystal_y: float = 0.0
var _crystal_scale: Vector3 = Vector3.ONE
var _crystal_light_energy: float = 0.0
var _crystal_light_color: Color = Color.WHITE
var _warmed_up: bool = false
var _fx_home: Transform3D = Transform3D.IDENTITY

# Camera rig values, animated by the timeline and applied in _process().
var _cam_pos: Vector3 = Vector3.ZERO
var _look: Vector3 = Vector3.ZERO
var _orbit: float = 0.0
var _shake: float = 0.0

# SummonFX frame stats.
var _fx_frames: int = 0
var _fx_time: float = 0.0
var _fx_worst: float = 0.0
var _fx_worst_at: float = 0.0
var _fx_slow: int = 0
var _fx_before: float = 0.0
var _fx_peak_particles: int = 0
var _fx_peak_lights: int = 0


## Call once, after adding this node under the shrine.
func setup(shrine: Node3D, ui: CanvasLayer) -> void:
	_shrine = shrine
	_ui = ui
	_crystal = shrine.get_node_or_null("Crystal") as Node3D
	_crystal_light = shrine.get_node_or_null("Crystal/CrystalLight") as OmniLight3D
	_cam_start = shrine.get_node_or_null("CinePoints/CamStart") as Marker3D
	_cam_close = shrine.get_node_or_null("CinePoints/CamClose") as Marker3D
	_pedestal = shrine.get_node_or_null("CinePoints/Pedestal") as Marker3D
	_camera = Camera3D.new()
	_camera.name = "CineCamera"
	_camera.fov = FOV_WIDE
	add_child(_camera)
	_stage = Node3D.new()
	_stage.name = "Stage"
	add_child(_stage)
	_stage.position = _pedestal.position if _pedestal != null else Vector3(0, 0.5, 0)
	_build_fx()
	_build_overlay()
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		_styles[tier] = _load_style(tier)
	tree_exiting.connect(_finish)
	set_process_input(false)
	set_process(false)


func is_playing() -> bool:
	return _playing


## The camera that is current while playing (tests compare against it).
func get_camera() -> Camera3D:
	return _camera


## Planned length of the current/last sequence (seconds at speed 1).
func get_duration() -> float:
	return _duration


func get_style(tier: CreatureData.Tier) -> SummonStyle:
	return _styles.get(tier, SummonStyle.new())


## Extra lights currently on (flash + beam). Both are visible = false when idle.
func lights_on() -> int:
	return int(_flash_light.visible) + int(_beam_light.visible)


## Upper bound on particles alive right now (an emitter counts fully until its last particle dies).
func live_particles() -> int:
	var now: float = Time.get_ticks_msec() / 1000.0
	var total: int = 0
	for p: CPUParticles3D in _particle_until:
		if p.emitting or now < float(_particle_until[p]):
			total += p.amount
	return total


## Starts the sequence for `results` (already resolved and saved). Returns at once; await `finished`
## (or check is_playing()) to know when it is over. `play_speed` > 1 only for tests.
func play(results: Array[GachaSystem.PullResult], play_speed: float = 1.0) -> void:
	if _playing or results.is_empty() or _camera == null:
		return
	_speed = maxf(play_speed, 0.01)
	_run_id += 1
	flash_log.clear()
	var best: GachaSystem.PullResult = results[0]
	for r: GachaSystem.PullResult in results:
		if r.data.tier > best.data.tier:
			best = r
	var style: SummonStyle = get_style(best.data.tier)
	_style_name = CreatureData.tier_name(style.tier).to_lower()
	_reduced = FxSettings.is_reduced()
	_begin()
	last_highlights = pick_highlights(results) if results.size() > 1 else ([] as Array[GachaSystem.PullResult])
	var k: float = style.reduced_duration / maxf(style.duration, 0.01) if _reduced else 1.0
	var end: float = style.duration * k
	if not test_stall:
		if results.size() == 1:
			end = _build_sequence(style, best, k)
		elif last_highlights.is_empty():
			end = _build_sequence(style, best, X10_BUILDUP * k)  # no Epic/Legendary: short build-up reveals the best
		else:
			end = _build_highlight_reel(style, last_highlights, X10_BUILDUP * k)
		_at(end, _finish)
	_duration = end
	var token: int = _run_id
	get_tree().create_timer((_duration + WATCHDOG_MARGIN) / _speed).timeout.connect(_on_watchdog.bind(token))


## The x10 highlight picks: the MAX_HIGHLIGHTS best Epic/Legendary results (higher tier first, then pull
## order), returned lowest tier first so the best comes last.
static func pick_highlights(results: Array[GachaSystem.PullResult]) -> Array[GachaSystem.PullResult]:
	var picks: Array[int] = []
	for i: int in results.size():
		if results[i].data.tier >= CreatureData.Tier.EPIC:
			picks.append(i)
	picks.sort_custom(func(a: int, b: int) -> bool:
		return results[a].data.tier > results[b].data.tier or (results[a].data.tier == results[b].data.tier and a < b))
	picks = picks.slice(0, MAX_HIGHLIGHTS)
	picks.sort_custom(func(a: int, b: int) -> bool:
		return results[a].data.tier < results[b].data.tier or (results[a].data.tier == results[b].data.tier and a < b))
	var out: Array[GachaSystem.PullResult] = []
	for i: int in picks:
		out.append(results[i])
	return out


## Ends the sequence now (button, Esc, Space, click). The results UI then appears immediately.
func skip() -> void:
	if not _playing:
		return
	skipped.emit()
	_finish()


## Draws every effect once (transparent, in front of the current camera) so WebGL compiles their shaders
## now instead of stalling the first summon. GachaUI calls this the first time the shrine menu opens.
func warm_up() -> void:
	if _warmed_up or _playing:
		return
	_warmed_up = true
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_fx.global_transform = Transform3D(Basis.IDENTITY, cam.global_transform * Vector3(0, -0.5, -3.0))
	for p: CPUParticles3D in _emitters():
		p.amount = 4
		p.color = Color(1, 1, 1, 0)
		p.one_shot = true
		p.restart()
		p.emitting = true
	_flash_light.light_energy = 0.002
	_flash_light.visible = true
	_beam_light.light_energy = 0.002
	_beam_light.visible = true
	_beam_mat.albedo_color.a = 0.0
	_beam.visible = true
	# The title card's big outlined text: build its glyphs and 2D shaders now (browser: a 41 ms hitch otherwise).
	_overlay.visible = true
	_skip_hint.visible = false
	_skip_button.visible = false
	_title_name.text = WARM_GLYPHS
	_title_tier.text = WARM_GLYPHS.to_upper()
	_title.modulate.a = 0.01
	_title.visible = true
	for n: int in 3:
		await get_tree().process_frame
	_skip_hint.visible = true
	_skip_button.visible = true
	_title.visible = false
	if _playing:
		return  # play() already moved the effects home and reset them
	_overlay.visible = false
	_fx.transform = _fx_home
	_reset_fx()


func is_warmed_up() -> bool:
	return _warmed_up


func _input(event: InputEvent) -> void:
	if not _playing:
		return
	var key := event as InputEventKey
	var mouse := event as InputEventMouseButton
	var wants_skip: bool = (key != null and key.pressed and not key.echo
			and (key.keycode == KEY_ESCAPE or key.keycode == KEY_SPACE)) \
		or (mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT) \
		or event.is_action_pressed(&"ui_cancel")
	if wants_skip:
		get_viewport().set_input_as_handled()
		skip()


func _process(delta: float) -> void:
	if not _playing:
		set_process(false)
		return
	var pivot: Vector3 = _shrine.global_position if _shrine != null else global_position
	var pos: Vector3 = pivot + (_cam_pos - pivot).rotated(Vector3.UP, deg_to_rad(_orbit))
	_camera.global_position = pos
	if not pos.is_equal_approx(_look):
		_camera.look_at(_look, Vector3.UP)
	_camera.h_offset = randf_range(-_shake, _shake)
	_camera.v_offset = randf_range(-_shake, _shake)
	_fx_frames += 1
	if delta > _fx_worst:
		_fx_worst = delta
		_fx_worst_at = _fx_time
	_fx_time += delta
	if delta > 0.034:
		_fx_slow += 1
	_fx_peak_particles = maxi(_fx_peak_particles, live_particles())
	_fx_peak_lights = maxi(_fx_peak_lights, lights_on())


# --- Begin / finish -------------------------------------------------------------

func _begin() -> void:
	_playing = true
	_prev_camera = get_viewport().get_camera_3d()
	GameManager.push_ui_lock()
	_lock_held = true
	if _ui != null:
		_ui_was_visible = _ui.visible
		_ui.visible = false
	_player = get_tree().get_first_node_in_group(&"player") as Node3D
	if _player != null:
		_player_was_visible = _player.visible
		_player.visible = false
	_hidden_huds.clear()
	for node: Node in get_tree().get_nodes_in_group(&"hud"):
		var hud := node as CanvasLayer
		if hud != null and hud.visible:
			hud.visible = false
			_hidden_huds.append(hud)
	if _crystal != null:
		_crystal_y = _crystal.position.y
		_crystal_scale = _crystal.scale
	if _crystal_light != null:
		_crystal_light_energy = _crystal_light.light_energy
		_crystal_light_color = _crystal_light.light_color
	_cam_pos = _cam_start_pos()
	_look = _crystal_target()
	_orbit = 0.0
	_shake = 0.0
	_camera.global_position = _cam_pos
	_camera.look_at(_look, Vector3.UP)
	_camera.fov = FOV_WIDE
	_camera.make_current()
	_overlay.visible = true
	_flash.color.a = 0.0
	_fx.transform = _fx_home  # a warm-up may still be running
	_reset_fx()
	_fx_frames = 0
	_fx_time = 0.0
	_fx_worst = 0.0
	_fx_worst_at = 0.0
	_fx_slow = 0
	_fx_before = Engine.get_frames_per_second()  # the last second of normal play, for comparison
	_fx_peak_particles = 0
	_fx_peak_lights = 0
	set_process_input(true)
	set_process(true)


## Single exit. Safe to call any number of times, from any path.
func _finish() -> void:
	if not _playing:
		return
	_playing = false
	set_process_input(false)
	set_process(false)
	for t: Tween in _tweens:
		if t != null and t.is_valid():
			t.kill()
	_tweens.clear()
	_camera.current = false
	_camera.h_offset = 0.0
	_camera.v_offset = 0.0
	if is_instance_valid(_prev_camera) and _prev_camera.is_inside_tree():
		_prev_camera.make_current()
	elif is_instance_valid(_player) and _player.is_inside_tree():
		var fallback := _player.find_child("Camera3D", true, false) as Camera3D
		if fallback != null:
			fallback.make_current()
	_prev_camera = null
	if is_instance_valid(_player):
		_player.visible = _player_was_visible
	_player = null
	if is_instance_valid(_ui):
		_ui.visible = _ui_was_visible
	for hud: CanvasLayer in _hidden_huds:
		if is_instance_valid(hud):
			hud.visible = true
	_hidden_huds.clear()
	if is_instance_valid(_crystal):
		_crystal.position.y = _crystal_y
		_crystal.scale = _crystal_scale
	if is_instance_valid(_crystal_light):
		_crystal_light.light_energy = _crystal_light_energy
		_crystal_light.light_color = _crystal_light_color
	for child: Node in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()
	_reveal_anim = null
	_title.visible = false
	_reset_fx()
	_overlay.visible = false
	_flash.color.a = 0.0
	_report_fx()
	if _lock_held:
		_lock_held = false
		GameManager.pop_ui_lock()
	finished.emit()


func _on_watchdog(token: int) -> void:
	if token == _run_id and _playing:
		if test_stall:
			print("SummonCinematic: watchdog ended the stalled test sequence.")
		else:
			push_warning("SummonCinematic: watchdog ended a sequence that did not complete.")
		_finish()


func _report_fx() -> void:
	if _fx_frames == 0:
		return
	last_fx_report = ("SummonFX %s: %.1f s, avg %.0f fps (before %.0f), worst frame %.0f ms at %.1f s, "
		+ "%d frames > 34 ms, peak particles %d, lights %d, reduced=%s") % [
		_style_name, _fx_time, float(_fx_frames) / maxf(_fx_time, 0.001), _fx_before, _fx_worst * 1000.0, _fx_worst_at,
		_fx_slow, _fx_peak_particles, _fx_peak_lights, str(FxSettings.is_reduced())]
	print(last_fx_report)


# --- Sequence -----------------------------------------------------------------------

## Schedules one tier's build-up, flash and reveal of `result` with every time multiplied by `k`.
## Returns the end time (timeline seconds).
func _build_sequence(style: SummonStyle, result: GachaSystem.PullResult, k: float, with_reveal: bool = true) -> float:
	var start: Vector3 = _cam_start_pos()
	var close: Vector3 = _cam_close_pos()
	var crystal: Vector3 = _crystal_target()
	var reveal_look: Vector3 = _pedestal_world() + Vector3(0, 0.8, 0)
	var reveal_pos: Vector3 = close + Vector3(0, -0.8, 0)
	var flash_t: float = style.flash_at * k
	var end: float = style.duration * k if with_reveal else flash_t + HIGHLIGHT_LEAD

	# Camera: dolly (and orbit) in during the charge, then settle on the reveal shot (lower, narrower).
	_track(0.0).tween_property(self, "_cam_pos", start.lerp(close, style.dolly_amount), style.dolly_time * k) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if not is_zero_approx(style.orbit_degrees):
		_track(0.0).tween_property(self, "_orbit", style.orbit_degrees, flash_t).set_trans(Tween.TRANS_SINE)
	var pull_t: float = style.pullback_at * k if with_reveal else flash_t
	_track(pull_t).tween_property(self, "_cam_pos", reveal_pos, end - pull_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_track(pull_t).tween_property(self, "_look", reveal_look, (end - pull_t) * 0.6).set_trans(Tween.TRANS_SINE)
	_track(pull_t).tween_property(self, "_orbit", style.orbit_degrees * 0.5, end - pull_t).set_trans(Tween.TRANS_SINE)
	_track(pull_t).tween_property(_camera, "fov", FOV_REVEAL, (end - pull_t) * 0.7).set_trans(Tween.TRANS_SINE)

	# Charge: particles, crystal glow, rising sound, optional sky beam.
	_at(0.0, _start_charge.bind(style))
	_at(0.0, AudioManager.play_sfx.bind(style.charge_sound, -2.0, 1.0))
	if style.rising_pitch:
		_at(flash_t * 0.4, AudioManager.play_sfx.bind(style.charge_sound, -3.0, 1.15))
		_at(flash_t * 0.75, AudioManager.play_sfx.bind(style.charge_sound, -3.0, 1.35))
	if _crystal_light != null:
		var glow := _track(0.0)
		glow.tween_property(_crystal_light, "light_color", style.color, flash_t * 0.5)
		glow.parallel().tween_property(_crystal_light, "light_energy", _crystal_light_energy + style.light_energy * 0.5, flash_t)
	if style.beam_at >= 0.0 and style.beam_at < style.flash_at:
		var beam_t: float = style.beam_at * k
		_at(beam_t, _start_beam.bind(style))
		_track(beam_t).tween_property(_beam_mat, "albedo_color:a", 0.55, flash_t - beam_t)
		_track(beam_t).tween_property(_beam_light, "light_energy", style.light_energy * 0.6, flash_t - beam_t)
		if style.sky_tilt:
			var half: float = (flash_t - beam_t) * 0.5
			var tilt := _track(beam_t)
			tilt.tween_property(self, "_look", crystal + Vector3(0, 3.5, 0), half).set_trans(Tween.TRANS_SINE)
			tilt.tween_property(self, "_look", crystal, half).set_trans(Tween.TRANS_SINE)

	# After the flash the beam and the crystal glow fade, so the reveal is not washed out.
	if style.beam_at >= 0.0 and style.beam_at < style.flash_at:
		var fade := _track(flash_t)
		fade.tween_property(_beam_mat, "albedo_color:a", 0.0, 1.2 * k)
		fade.parallel().tween_property(_beam_light, "light_energy", 0.0, 1.2 * k)
		fade.tween_callback(_beam_light.set_visible.bind(false))
		fade.tween_callback(_beam.set_visible.bind(false))
	if _crystal_light != null:
		_track(flash_t + 0.2 * k).tween_property(_crystal_light, "light_energy", _crystal_light_energy, 0.8 * k)

	# Flash: one soft pulse (screen + light), the burst, the flash sound and an optional shake.
	_at(flash_t, _stop_charge)
	_flash_event(flash_t, style.color, style.flash_alpha, style.light_energy)
	_at(flash_t, AudioManager.play_sfx.bind(style.flash_sound, 0.0, 1.0))
	_at(flash_t, _emit_burst.bind(style))
	if style.shake_time > 0.0 and not _reduced:
		var shake := _track(flash_t)
		shake.tween_property(self, "_shake", style.shake_strength, 0.02)
		shake.tween_property(self, "_shake", 0.0, style.shake_time * k)

	# Reveal: the crystal lifts out of the way, the creature arrives on the pedestal.
	var reveal_t: float = style.reveal_at * k if with_reveal else flash_t + 0.3 * k
	if _crystal != null:
		_track(maxf(reveal_t - 0.3 * k, 0.0)).tween_property(_crystal, "position:y", _crystal_y + CRYSTAL_LIFT, 0.4 * k) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if not with_reveal:
		return end
	var shown := _make_reveal_object(result, style)
	_stage.add_child(shown)
	var final_scale: Vector3 = shown.scale
	shown.scale = final_scale * 0.01
	shown.position.y = -0.4
	_at(reveal_t, AudioManager.play_sfx.bind(style.reveal_sound, 0.0, 1.0))
	_at(reveal_t, _animate_reveal.bind(shown))
	if style.title_at >= 0.0 and style.title_at < style.duration:
		var title_t: float = style.title_at * k
		_title_in(title_t, result, shown, k)
	var arrive := _track(reveal_t)
	arrive.tween_property(shown, "scale", final_scale, style.reveal_time * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	arrive.parallel().tween_property(shown, "position:y", 0.0, style.reveal_time * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return end


## Fades the title card in at `at` and the name plate (which says the same, smaller) out.
func _title_in(at: float, result: GachaSystem.PullResult, shown: Node3D, k: float) -> void:
	_at(at, _show_title.bind(result))
	_track(at).tween_property(_title, "modulate:a", 1.0, 0.4 * k)
	var plate := shown.get_node_or_null("NamePlate") as Label3D
	if plate != null:
		var fade := _track(at)
		fade.tween_property(plate, "modulate:a", 0.0, 0.3 * k)
		fade.parallel().tween_property(plate, "outline_modulate:a", 0.0, 0.3 * k)


## x10 with Epic/Legendary results: one shortened build-up in the best tier's style, then each highlight
## for HIGHLIGHT_TIME (its own flash, sound, burst and name plate; the title card for a Legendary).
func _build_highlight_reel(style: SummonStyle, highlights: Array[GachaSystem.PullResult], k: float) -> float:
	var t: float = _build_sequence(style, highlights.back(), k, false)
	var step: float = HIGHLIGHT_TIME_REDUCED if _reduced else HIGHLIGHT_TIME
	for h: GachaSystem.PullResult in highlights:
		var h_style := get_style(h.data.tier)
		_flash_event(t, h_style.color, h_style.flash_alpha * 0.7, h_style.light_energy * 0.7)
		_at(t, _show_highlight.bind(h, h_style))
		_at(t, AudioManager.play_sfx.bind(h_style.reveal_sound, 0.0, 1.0))
		t += step
	return t


## Swaps the creature on the pedestal for `result`: pops in, cheers, bursts in its tier colour.
func _show_highlight(result: GachaSystem.PullResult, h_style: SummonStyle) -> void:
	var old := get_reveal_node()
	if old != null:
		_stage.remove_child(old)
		old.queue_free()
	_title.visible = false
	var shown := _make_reveal_object(result, h_style)
	_stage.add_child(shown)
	var final_scale: Vector3 = shown.scale
	shown.scale = final_scale * 0.01
	_track(0.0).tween_property(shown, "scale", final_scale, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animate_reveal(shown)
	_emit_burst(h_style)
	if h_style.title_at >= 0.0:
		_title_in(0.25, result, shown, 1.0)


## The creature for `result`: its model fitted to FIT_SIZE (or a capsule in its placeholder colour when it has
## no model), with a name plate above it (name, NEW! / Duplicate, PITY!).
func _make_reveal_object(result: GachaSystem.PullResult, _style: SummonStyle) -> Node3D:
	var root := Node3D.new()
	root.name = "Reveal"
	var height: float = FIT_SIZE
	var model := CreatureModel.instance_fitted(result.data.model_scene, FIT_SIZE, 0.0, result.data.paint_preset)
	if model != null:
		model.name = "Model"
		root.add_child(model)
		height = CreatureModel.local_aabb(model).size.y * model.scale.y
	else:
		var body := MeshInstance3D.new()
		body.name = "Placeholder"
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.35
		capsule.height = 1.1
		body.mesh = capsule
		var mat := StandardMaterial3D.new()
		mat.albedo_color = result.data.placeholder_color
		mat.emission_enabled = true
		mat.emission = result.data.placeholder_color
		mat.emission_energy_multiplier = 0.4
		body.material_override = mat
		body.position.y = 0.55
		root.add_child(body)
		height = 1.1
	var plate := Label3D.new()
	plate.name = "NamePlate"
	plate.text = "%s\n%s" % [result.data.display_name, reveal_note(result)]
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.no_depth_test = true
	plate.font_size = 44
	plate.pixel_size = 0.005
	plate.outline_size = 12
	plate.modulate = CreatureData.tier_color(result.data.tier).lerp(Color.WHITE, 0.2)
	plate.outline_modulate = Color(0.05, 0.03, 0.08)
	plate.position.y = height + 0.35
	root.add_child(plate)
	return root


## The tag under the name: "NEW!" or "Duplicate +5% (xN)", plus "PITY!" when the pity counter forced it.
static func reveal_note(result: GachaSystem.PullResult) -> String:
	var note: String = "NEW!" if result.is_new else "Duplicate +5%% (x%d)" % (result.instance.duplicates if result.instance != null else 1)
	return note + ("   PITY!" if result.was_pity else "")


## Plays the model's cheer once, then loops its idle (Quaternius clip names; none = holds still).
func _animate_reveal(shown: Node3D) -> void:
	_reveal_anim = CreatureModel.find_animation_player(shown)
	if _reveal_anim == null:
		return
	_reveal_anim.speed_scale = _speed
	var idle: StringName = CreatureModel.first_clip(_reveal_anim, CreatureModel.IDLE_CLIPS)
	var cheer: StringName = CreatureModel.first_clip(_reveal_anim, CreatureModel.CHEER_CLIPS)
	if idle != &"":
		_reveal_anim.get_animation(idle).loop_mode = Animation.LOOP_LINEAR
	if cheer != &"":
		_reveal_anim.play(cheer, 0.1)
		if idle != &"":
			_reveal_anim.queue(idle)
	elif idle != &"":
		_reveal_anim.play(idle, 0.1)


## The clip the revealed creature is playing (&"" if none).
func get_reveal_clip() -> StringName:
	return _reveal_anim.current_animation if is_instance_valid(_reveal_anim) else &""


## The creature node on the pedestal while playing (null otherwise).
func get_reveal_node() -> Node3D:
	return _stage.get_node_or_null("Reveal") as Node3D


func is_title_visible() -> bool:
	return _title.visible and _title.modulate.a > 0.01


func _show_title(result: GachaSystem.PullResult) -> void:
	_title_name.text = result.data.display_name
	_title_name.add_theme_color_override("font_color", CreatureData.tier_color(result.data.tier))
	_title_tier.text = "%s  -  %s" % [CreatureData.tier_name(result.data.tier).to_upper(), reveal_note(result)]
	_title.modulate.a = 0.0
	_title.visible = true


## One flash: a single soft pulse of the screen overlay and the flash light together. Skipped when it would
## come less than MIN_FLASH_GAP after the previous one, so flashes never exceed ~3 per second.
func _flash_event(at: float, color: Color, alpha: float, energy: float) -> void:
	if not flash_log.is_empty() and at - flash_log.back() < MIN_FLASH_GAP:
		return
	flash_log.append(at)
	var tint: Color = color.lerp(Color.WHITE, 0.5)
	var rise: float = 0.25 if _reduced else 0.08
	var fall: float = 0.6 if _reduced else 0.35
	var peak: float = alpha * (0.5 if _reduced else 1.0)
	var screen := _track(at)
	screen.tween_callback(_set_flash_color.bind(tint))
	screen.tween_property(_flash, "color:a", peak, rise)
	screen.tween_property(_flash, "color:a", 0.0, fall).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var light := _track(at)
	light.tween_callback(_show_flash_light.bind(color))
	light.tween_property(_flash_light, "light_energy", energy * (0.5 if _reduced else 1.0), rise)
	light.tween_property(_flash_light, "light_energy", 0.0, fall)
	light.tween_callback(_flash_light.set_visible.bind(false))


func _set_flash_color(tint: Color) -> void:
	_flash.color = Color(tint.r, tint.g, tint.b, _flash.color.a)


func _show_flash_light(color: Color) -> void:
	_flash_light.light_color = color
	_flash_light.light_energy = 0.0
	_flash_light.visible = true


# --- Effects ------------------------------------------------------------------------

func _start_charge(style: SummonStyle) -> void:
	_emit(_motes, style.motes, style.color, false)
	_emit(_ring, style.ring, style.color, false)
	_emit(_vortex, style.vortex, style.color, false)


func _stop_charge() -> void:
	for p: CPUParticles3D in [_motes, _ring, _vortex, _beam_motes]:
		if p.emitting:
			p.emitting = false
			_particle_until[p] = Time.get_ticks_msec() / 1000.0 + p.lifetime / _speed


func _start_beam(style: SummonStyle) -> void:
	_beam_mat.albedo_color = Color(style.color.r, style.color.g, style.color.b, 0.0)
	_beam.visible = true
	_beam_light.light_color = style.color
	_beam_light.light_energy = 0.0
	_beam_light.visible = true
	_emit(_beam_motes, style.beam_motes, style.color.lerp(Color.WHITE, 0.4), false)


func _emit_burst(style: SummonStyle) -> void:
	_emit(_burst, style.burst, style.color.lerp(Color.WHITE, 0.3), true)


## Starts `p` with `amount` particles (0 = stays off). One-shot bursts expire after their lifetime.
func _emit(p: CPUParticles3D, amount: int, color: Color, one_shot: bool) -> void:
	if amount <= 0 or _reduced:
		return
	p.amount = amount
	p.color = color
	p.one_shot = one_shot
	p.speed_scale = _speed
	p.restart()
	p.emitting = true
	_particle_until[p] = Time.get_ticks_msec() / 1000.0 + p.lifetime / _speed if one_shot else INF


## Everything off and invisible: particles cleared, lights and beam hidden.
func _reset_fx() -> void:
	for p: CPUParticles3D in _emitters():
		p.emitting = false
		if p.is_inside_tree():
			p.restart()  # clears live particles (needs the tree)
			p.emitting = false
		p.speed_scale = 1.0
	_particle_until.clear()
	_flash_light.visible = false
	_flash_light.light_energy = 0.0
	_beam_light.visible = false
	_beam_light.light_energy = 0.0
	_beam.visible = false
	_beam_mat.albedo_color.a = 0.0


func _emitters() -> Array[CPUParticles3D]:
	return [_motes, _ring, _vortex, _burst, _beam_motes]


# --- Timeline helpers -------------------------------------------------------------

## A new tracked tween, scaled by the play speed, that first waits `at` seconds (timeline time).
func _track(at: float) -> Tween:
	var t := create_tween()
	t.set_speed_scale(_speed)
	if at > 0.0:
		t.tween_interval(at)
	_tweens.append(t)
	return t


## Calls `callable` at timeline time `at`.
func _at(at: float, callable: Callable) -> void:
	_track(at).tween_callback(callable)


func _crystal_target() -> Vector3:
	return _crystal.global_position if _crystal != null else global_position + Vector3(0, 2.3, 0)


func _pedestal_world() -> Vector3:
	return _pedestal.global_position if _pedestal != null else global_position + Vector3(0, 0.5, 0)


func _cam_start_pos() -> Vector3:
	return _cam_start.global_position if _cam_start != null else global_position + Vector3(0, 2.4, 6.0)


func _cam_close_pos() -> Vector3:
	return _cam_close.global_position if _cam_close != null else global_position + Vector3(0, 2.4, 4.2)


func _load_style(tier: CreatureData.Tier) -> SummonStyle:
	var path: String = STYLE_DIR + CreatureData.tier_name(tier).to_lower() + ".tres"
	var style := load(path) as SummonStyle if ResourceLoader.exists(path) else null
	if style == null:
		style = SummonStyle.new()
		style.tier = tier
		style.color = CreatureData.tier_color(tier)
	return style


# --- Building -------------------------------------------------------------------------

func _build_fx() -> void:
	_fx = Node3D.new()
	_fx.name = "Fx"
	add_child(_fx)
	_fx_home = _fx.transform
	var crystal_local := Vector3(0, 2.3, 0)
	var pedestal_local: Vector3 = _stage.position

	_flash_light = OmniLight3D.new()
	_flash_light.name = "FlashLight"
	_flash_light.position = pedestal_local + Vector3(0, 1.5, 1.2)
	_flash_light.omni_range = 7.0
	_fx.add_child(_flash_light)
	_beam_light = OmniLight3D.new()
	_beam_light.name = "BeamLight"
	_beam_light.position = pedestal_local + Vector3(0, 3.0, 0)
	_beam_light.omni_range = 8.0
	_fx.add_child(_beam_light)

	_beam = MeshInstance3D.new()
	_beam.name = "Beam"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.7
	cyl.bottom_radius = 0.45
	cyl.height = 40.0
	cyl.radial_segments = 16
	cyl.cap_top = false
	cyl.cap_bottom = false
	_beam.mesh = cyl
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.albedo_color = Color(1, 0.8, 0.3, 0.0)
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.position = pedestal_local + Vector3(0, 20.0, 0)
	_fx.add_child(_beam)

	var soft := _particle_material()
	_motes = _make_emitter("ChargeMotes", 0.8, soft)
	_motes.position = crystal_local
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_motes.emission_sphere_radius = 2.2
	_motes.radial_accel_min = -9.0
	_motes.radial_accel_max = -7.0
	_motes.gravity = Vector3.ZERO

	_ring = _make_emitter("Ring", 1.0, soft)
	_ring.position = pedestal_local + Vector3(0, 0.1, 0)
	_ring.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_ring.emission_ring_axis = Vector3.UP
	_ring.emission_ring_radius = 1.3
	_ring.emission_ring_inner_radius = 1.15
	_ring.emission_ring_height = 0.05
	_ring.direction = Vector3.UP
	_ring.spread = 5.0
	_ring.initial_velocity_min = 0.8
	_ring.initial_velocity_max = 1.4
	_ring.gravity = Vector3.ZERO

	_vortex = _make_emitter("Vortex", 1.4, soft)
	_vortex.position = pedestal_local + Vector3(0, 0.2, 0)
	_vortex.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_vortex.emission_ring_axis = Vector3.UP
	_vortex.emission_ring_radius = 1.6
	_vortex.emission_ring_inner_radius = 1.2
	_vortex.emission_ring_height = 0.1
	_vortex.direction = Vector3.UP
	_vortex.spread = 10.0
	_vortex.initial_velocity_min = 0.3
	_vortex.initial_velocity_max = 0.6
	_vortex.tangential_accel_min = 5.0
	_vortex.tangential_accel_max = 7.0
	_vortex.radial_accel_min = -2.2
	_vortex.radial_accel_max = -1.6
	_vortex.gravity = Vector3(0, 1.4, 0)

	_burst = _make_emitter("Burst", 1.0, soft)
	_burst.position = pedestal_local + Vector3(0, 0.8, 0)
	_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_burst.emission_sphere_radius = 0.3
	_burst.explosiveness = 1.0
	_burst.direction = Vector3.UP
	_burst.spread = 180.0
	_burst.initial_velocity_min = 2.5
	_burst.initial_velocity_max = 4.5
	_burst.gravity = Vector3(0, -3.0, 0)
	_burst.damping_min = 1.5
	_burst.damping_max = 2.5

	_beam_motes = _make_emitter("BeamMotes", 1.6, soft)
	_beam_motes.position = pedestal_local + Vector3(0, 5.0, 0)
	_beam_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_beam_motes.emission_box_extents = Vector3(0.35, 4.0, 0.35)
	_beam_motes.direction = Vector3.DOWN
	_beam_motes.spread = 5.0
	_beam_motes.initial_velocity_min = 2.0
	_beam_motes.initial_velocity_max = 3.5
	_beam_motes.gravity = Vector3.ZERO
	_reset_fx()


func _make_emitter(emitter_name: String, lifetime: float, mat: StandardMaterial3D) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = emitter_name
	p.amount = 1
	p.lifetime = lifetime
	p.emitting = false
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	quad.material = mat
	p.mesh = quad
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.2))
	p.scale_amount_curve = shrink
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.7, Color.WHITE)
	p.color_ramp = fade
	_fx.add_child(p)
	return p


## Soft round glow, tinted per particle by the emitter colour.
func _particle_material() -> StandardMaterial3D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.8))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = 32
	tex.height = 32
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	return m


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "Overlay"
	_overlay.layer = 11
	_overlay.visible = false
	add_child(_overlay)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(root)
	_flash = ColorRect.new()
	_flash.name = "Flash"
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	root.add_child(_flash)
	_title = VBoxContainer.new()
	_title.name = "TitleCard"
	_title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.position = Vector2(0, 70)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.visible = false
	_title_name = UIKit.make_label("", 44, UIKit.COLOR_GOLD, true)
	_title_name.add_theme_constant_override("outline_size", 10)
	_title_name.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.08))
	_title.add_child(_title_name)
	_title_tier = UIKit.make_label("", 20, Color.WHITE, true)
	_title_tier.add_theme_constant_override("outline_size", 8)
	_title_tier.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.08))
	_title.add_child(_title_tier)
	root.add_child(_title)
	_skip_hint = UIKit.make_label("Esc / Space / Click to skip", 14, Color(1, 1, 1, 0.7))
	_skip_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_skip_hint.position = Vector2(20, -40)
	_skip_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_skip_hint)
	_skip_button = UIKit.make_button("Skip", Vector2(110, 42))
	_skip_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip_button.position = Vector2(-130, -62)
	_skip_button.pressed.connect(skip)
	root.add_child(_skip_button)
