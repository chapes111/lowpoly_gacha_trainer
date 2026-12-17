class_name CameraRig
extends Node3D
## WoW-style orbit camera.
##  - Hold RIGHT mouse: orbit + the character turns to face the camera direction.
##  - Hold LEFT mouse: orbit only (character keeps its heading).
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

var _is_orbiting: bool = false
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
				_is_orbiting = mb.pressed
				_update_mouse_mode()
			MOUSE_BUTTON_WHEEL_UP:
				_target_zoom = clampf(_target_zoom - zoom_step, min_zoom, max_zoom)
			MOUSE_BUTTON_WHEEL_DOWN:
				_target_zoom = clampf(_target_zoom + zoom_step, min_zoom, max_zoom)
	elif event is InputEventMouseMotion and (is_steering or _is_orbiting):
		var mm := event as InputEventMouseMotion
		rotation.y -= mm.relative.x * mouse_sensitivity
		_pitch = clampf(
			_pitch - mm.relative.y * mouse_sensitivity,
			deg_to_rad(max_look_down_deg),
			deg_to_rad(max_look_up_deg)
		)
		_spring_arm.rotation.x = _pitch


func _process(delta: float) -> void:
	var t: float = 1.0 - exp(-zoom_smoothing * delta)
	_spring_arm.spring_length = lerpf(_spring_arm.spring_length, _target_zoom, t)


func _update_mouse_mode() -> void:
	if is_steering or _is_orbiting:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_input_lock_changed(is_locked: bool) -> void:
	if is_locked:
		is_steering = false
		_is_orbiting = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
