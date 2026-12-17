class_name SummonCinematic
extends Node3D
## Shrine summon cinematic. Purely visual: GachaUI resolves and saves every pull first, then calls play().
## Nothing here touches tokens, pity or the roster; the only shared state is one GameManager UI lock.
##
## While playing: a dedicated camera at the shrine is current, the Player node, the HUD and GachaUI are hidden, and
## Esc / Space / click are consumed in _input() (before ModalUI or any Control sees them) and skip.
## _finish() is the single, idempotent exit: it restores the camera, Player, GachaUI and crystal, clears
## every effect and pops the lock exactly once. It runs on completion, skip, the watchdog (duration + margin,
## in case a timeline callback errors and never completes) and when the node leaves the tree.
##
## The timeline is built from Tweens (one per track, all scaled by `speed`); sound cues are tween callbacks.

signal finished
signal skipped

## Extra seconds (at speed 1) the watchdog waits past the planned duration before forcing _finish().
const WATCHDOG_MARGIN: float = 3.0
const PLACEHOLDER_DURATION: float = 2.0

## Test hook: when true, play() builds no timeline, so only the watchdog can end the sequence.
var test_stall: bool = false

var _shrine: Node3D
var _ui: CanvasLayer
var _crystal: Node3D
var _cam_start: Marker3D
var _cam_close: Marker3D
var _pedestal: Marker3D

var _camera: Camera3D
var _overlay: CanvasLayer
var _flash: ColorRect
var _skip_button: Button
var _stage: Node3D

var _playing: bool = false
var _lock_held: bool = false
var _run_id: int = 0
var _speed: float = 1.0
var _duration: float = 0.0
var _tweens: Array[Tween] = []
var _prev_camera: Camera3D = null
var _player: Node3D = null
var _player_was_visible: bool = true
var _ui_was_visible: bool = true
var _hidden_huds: Array[CanvasLayer] = []
var _crystal_y: float = 0.0
var _crystal_scale: Vector3 = Vector3.ONE


## Call once, after adding this node under the shrine.
func setup(shrine: Node3D, ui: CanvasLayer) -> void:
	_shrine = shrine
	_ui = ui
	_crystal = shrine.get_node_or_null("Crystal") as Node3D
	_cam_start = shrine.get_node_or_null("CinePoints/CamStart") as Marker3D
	_cam_close = shrine.get_node_or_null("CinePoints/CamClose") as Marker3D
	_pedestal = shrine.get_node_or_null("CinePoints/Pedestal") as Marker3D
	_camera = Camera3D.new()
	_camera.name = "CineCamera"
	_camera.fov = 55.0
	add_child(_camera)
	_stage = Node3D.new()
	_stage.name = "Stage"
	add_child(_stage)
	if _pedestal != null:
		_stage.position = _pedestal.position
	_build_overlay()
	tree_exiting.connect(_finish)
	set_process_input(false)


func is_playing() -> bool:
	return _playing


## The camera that is current while playing (tests compare against it).
func get_camera() -> Camera3D:
	return _camera


## Planned length of the current/last sequence at speed 1 (seconds).
func get_duration() -> float:
	return _duration


## Starts the sequence for `results` (already resolved and saved). Returns at once; await `finished`
## (or check is_playing()) to know when it is over. `play_speed` > 1 only for tests.
func play(results: Array[GachaSystem.PullResult], play_speed: float = 1.0) -> void:
	if _playing or results.is_empty() or _camera == null:
		return
	_speed = maxf(play_speed, 0.01)
	_run_id += 1
	_begin()
	_duration = PLACEHOLDER_DURATION
	var token: int = _run_id
	get_tree().create_timer((_duration + WATCHDOG_MARGIN) / _speed).timeout.connect(_on_watchdog.bind(token))
	if test_stall:
		return
	_build_placeholder_timeline()


## Ends the sequence now (button, Esc, Space, click). The results UI then appears immediately.
func skip() -> void:
	if not _playing:
		return
	skipped.emit()
	_finish()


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
	if _cam_start != null:
		_camera.global_position = _cam_start.global_position
		_camera.look_at(_crystal_target(), Vector3.UP)
	_camera.make_current()
	_overlay.visible = true
	_flash.color.a = 0.0
	set_process_input(true)


## Single exit. Safe to call any number of times, from any path.
func _finish() -> void:
	if not _playing:
		return
	_playing = false
	set_process_input(false)
	for t: Tween in _tweens:
		if t != null and t.is_valid():
			t.kill()
	_tweens.clear()
	_camera.current = false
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
	for child: Node in _stage.get_children():
		child.queue_free()
	_overlay.visible = false
	_flash.color.a = 0.0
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


## Moves the camera from `from` to `to` (world positions) over `duration`, always looking at `target`.
func _camera_move(at: float, duration: float, from: Vector3, to: Vector3, target: Vector3) -> void:
	_track(at).tween_method(_camera_step.bind(from, to, target), 0.0, 1.0, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _camera_step(t: float, from: Vector3, to: Vector3, target: Vector3) -> void:
	_camera.global_position = from.lerp(to, t)
	if not _camera.global_position.is_equal_approx(target):
		_camera.look_at(target, Vector3.UP)


func _crystal_target() -> Vector3:
	return _crystal.global_position if _crystal != null else global_position + Vector3(0, 2.3, 0)


func _pedestal_world() -> Vector3:
	return _pedestal.global_position if _pedestal != null else global_position + Vector3(0, 0.5, 0)


# --- Stage (a): placeholder sequence ----------------------------------------------

func _build_placeholder_timeline() -> void:
	var start: Vector3 = _cam_start.global_position if _cam_start != null else global_position + Vector3(0, 2.4, 6)
	var close: Vector3 = _cam_close.global_position if _cam_close != null else global_position + Vector3(0, 2.5, 3.4)
	var reveal_target: Vector3 = _pedestal_world() + Vector3(0, 0.6, 0)
	_camera_move(0.0, 0.8, start, start.lerp(close, 0.5), _crystal_target())
	var orb := MeshInstance3D.new()
	orb.name = "PlaceholderOrb"
	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	orb.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.6, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.8, 0.6, 1.0)
	mat.emission_energy_multiplier = 1.5
	orb.material_override = mat
	orb.position = Vector3(0, 0.6, 0)
	orb.scale = Vector3.ONE * 0.01
	_stage.add_child(orb)
	_track(0.9).tween_property(orb, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_camera_move(1.2, 0.7, start.lerp(close, 0.5), start.lerp(close, 0.25), reveal_target)
	_at(PLACEHOLDER_DURATION, _finish)


# --- Overlay ------------------------------------------------------------------------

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
	var hint := UIKit.make_label("Esc / Space / Click to skip", 14, Color(1, 1, 1, 0.7))
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(20, -40)
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(hint)
	_skip_button = UIKit.make_button("Skip", Vector2(110, 42))
	_skip_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_skip_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skip_button.position = Vector2(-130, -62)
	_skip_button.pressed.connect(skip)
	root.add_child(_skip_button)
