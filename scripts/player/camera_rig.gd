class_name CameraRig
extends Node3D
## Third-person orbit camera.
##  - Click (left) in the game: mouse look. The pointer locks and the camera follows the mouse
##    until Esc, a menu opening, or the browser releasing the lock. The character turns to
##    face where it walks.
##  - Hold RIGHT mouse: orbit + the character turns to face the camera direction (steering).
##  - Mouse wheel: zoom. SpringArm3D pulls the camera in when walls get in the way.
## The rig yaws on its own node; the Player root never rotates, so movement stays camera-relative.

@export var mouse_sensitivity: float = 0.0035
@export_range(-89.0, 0.0) var max_look_down_deg: float = -75.0
@export_range(0.0, 89.0) var max_look_up_deg: float = 30.0
@export var min_zoom: float = 2.0
@export var max_zoom: float = 14.0
@export var zoom_step: float = 0.9
@export var zoom_smoothing: float = 10.0

@onready var _spring_arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D

## True while the right mouse button is held (character should face camera yaw).
var is_steering: bool = false
var _orbit_reported: bool = false

## Click-to-lock mouse look is on (pointer captured until released).
var _mouse_look: bool = false
## Set once the pointer is seen captured, so a release from outside (browser Esc) can be detected.
var _seen_captured: bool = false
var _pitch: float = deg_to_rad(-22.0)
var _target_zoom: float = 7.0

var yaw: float:
	get:
		return rotation.y


func _ready() -> void:
	_target_zoom = _spring_arm.spring_length
	_spring_arm.rotation.x = _pitch
	GameManager.input_lock_changed.connect(_on_input_lock_changed)


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_input_locked:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				is_steering = mb.pressed
				_update_mouse_mode()
			MOUSE_BUTTON_LEFT:
				if mb.pressed and not _mouse_look:
					set_mouse_look(true)
			MOUSE_BUTTON_WHEEL_UP:
				_target_zoom = clampf(_target_zoom - zoom_step, min_zoom, max_zoom)
			MOUSE_BUTTON_WHEEL_DOWN:
				_target_zoom = clampf(_target_zoom + zoom_step, min_zoom, max_zoom)
	elif event.is_action_pressed(&"ui_cancel") and _mouse_look:
		set_mouse_look(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and (is_steering or _mouse_look):
		var mm := event as InputEventMouseMotion
		rotation.y -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(
			_pitch - mm.relative.y * mouse_sensitivity,
			deg_to_rad(max_look_down_deg),
			deg_to_rad(max_look_up_deg)
		)
		_spring_arm.rotation.x = _pitch
		if not _orbit_reported:
			_orbit_reported = true
			GameManager.emit_event(&"camera_orbited")


func _process(delta: float) -> void:
	# Browsers release pointer lock themselves on Esc (the key never reaches the game): follow suit.
	if _mouse_look:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_seen_captured = true
		elif _seen_captured and not is_steering:
			_mouse_look = false
			_seen_captured = false
	var t: float = 1.0 - exp(-zoom_smoothing * delta)
	_spring_arm.spring_length = lerpf(_spring_arm.spring_length, _target_zoom, t)


func is_mouse_look() -> bool:
	return _mouse_look


func set_mouse_look(enabled: bool) -> void:
	_mouse_look = enabled
	_seen_captured = false
	_update_mouse_mode()


func _update_mouse_mode() -> void:
	if is_steering or _mouse_look:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_input_lock_changed(is_locked: bool) -> void:
	if is_locked:
		is_steering = false
		_mouse_look = false
		_seen_captured = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
