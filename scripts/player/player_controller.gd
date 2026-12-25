class_name PlayerController
extends CharacterBody3D
## Third-person character. Movement is relative to the CameraRig yaw.
## Scene tree: see scenes/player/player.tscn (ModelPivot/ModelSlot is where your .glb goes).

## Emitted when the nearest interactable changes. Empty string = nothing in range.
signal prompt_changed(text: String)
## Emitted after respawn() (spawn, falling out of the world, whiteout): followers snap back.
signal respawned
## Emitted after teleport() (debug teleports): followers snap back.
signal teleported

@export var walk_speed: float = 6.0
@export var acceleration: float = 45.0
@export var jump_velocity: float = 7.5
@export var turn_speed: float = 12.0
@export var fall_respawn_y: float = -25.0

## Set by Main at startup; used by respawn().
var spawn_position: Vector3 = Vector3(0.0, 1.0, 10.0)
## False while world combat has handed control to the lead creature: the trainer stands still and
## ignores move, jump and interact keys (the camera still orbits).
var controls_enabled: bool = true

## Physics ticks to stand still after a teleport or respawn (like WildMob._settle). For one step after a long jump
## the body's collision box spans the whole jump, so moving it then tests hundreds of metres of terrain: slow, and
## some of those contacts have no valid normal ("Vector3 cannot be normalized" warnings by the thousand).
const SETTLE_TICKS: int = 2

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
var _settle: int = 0
var _nearby: Array[Interactable] = []
var _current: Interactable = null
## AnimationPlayer of the imported model (null while the placeholder capsule is shown).
var _anim: AnimationPlayer = null
var _anim_state: StringName = &""
## Ticks until the next indoor check (the nameplate hides inside an IndoorArea).
var _room_check: int = 0

@onready var _camera_rig: CameraRig = $CameraRig
@onready var _model_pivot: Node3D = $ModelPivot
@onready var _sensor: Area3D = $InteractionSensor
@onready var nameplate: Label3D = $Nameplate


func _ready() -> void:
	_sensor.area_entered.connect(_on_sensor_area_entered)
	_sensor.area_exited.connect(_on_sensor_area_exited)
	_setup_animations()
	_add_character_light()


## A soft warm fill on characters only (render layer PaintedLook.CHAR_LAYER), from above the camera's left
## shoulder: it turns with the camera, so whatever the camera sees has a lit side. No shadows, no sky.
func _add_character_light() -> void:
	var light := DirectionalLight3D.new()
	light.name = "CharacterLight"
	light.light_color = Color(1.0, 0.9, 0.78)
	light.light_energy = 0.26
	light.light_cull_mask = PaintedLook.CHAR_LAYER
	light.shadow_enabled = false
	light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	light.rotation_degrees = Vector3(-38.0, 28.0, 0.0)
	light.visible = PaintedLook.enabled
	light.add_to_group(PaintedLook.LIGHT_GROUP)
	_camera_rig.add_child(light)


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_input_locked or not controls_enabled:
		return
	if event.is_action_pressed(&"interact") and _current != null:
		_current.interact(self)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	_room_check -= 1
	if _room_check <= 0:
		_room_check = 6
		nameplate.visible = not IndoorArea.is_inside(self)
	if _settle > 0:
		_settle -= 1
		velocity = Vector3.ZERO
		return
	var locked: bool = GameManager.is_input_locked

	var input_dir: Vector2 = Vector2.ZERO
	if not locked and controls_enabled:
		input_dir = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		if GameManager.watch_moves and input_dir != Vector2.ZERO:
			GameManager.watch_moves = false
			GameManager.emit_event(&"moved")
		if Input.is_action_just_pressed(&"jump") and is_on_floor():
			velocity.y = jump_velocity

	var move_dir: Vector3 = Locomotion.move_dir(input_dir, _camera_rig.yaw)
	Locomotion.accelerate(self, move_dir, walk_speed, acceleration, _gravity, delta)
	Locomotion.face(_model_pivot, move_dir, _camera_rig.is_steering, _camera_rig.yaw, turn_speed, delta)
	move_and_slide()
	_update_animation()

	if global_position.y < fall_respawn_y:
		respawn()
	_refresh_interaction_target()


func respawn() -> void:
	global_position = spawn_position
	velocity = Vector3.ZERO
	_settle = SETTLE_TICKS
	respawned.emit()


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_settle = SETTLE_TICKS
	teleported.emit()


## True while the trainer stands still after a teleport or respawn.
## Forgets every interactable in range and clears the prompt (map changes, loading a save, a wipe). The sensor is
## switched off and on, so one that really is still in range is reported again.
func clear_interactions() -> void:
	_nearby.clear()
	_current = null
	prompt_changed.emit("")
	_sensor.monitoring = false
	_sensor.monitoring = true


## The interactable whose prompt is showing, or null.
func interaction_target() -> Interactable:
	return _current


## Turns the trainer and the camera to `yaw` (radians; 0 faces -Z, PI/2 faces -X).
func face(yaw: float) -> void:
	_camera_rig.rotation.y = yaw
	_model_pivot.rotation.y = yaw


## The trainer's facing (radians, as face()).
func facing() -> float:
	return _model_pivot.rotation.y


func is_settling() -> bool:
	return _settle > 0


## Finds the model's AnimationPlayer (Quaternius-style clip names: Idle, Run, Jump) and loops
## the locomotion clips, which glTF imports as play-once.
func _setup_animations() -> void:
	_anim = _model_pivot.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim == null:
		return
	for clip: StringName in [&"Idle", &"Run", &"Walk"]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_play(&"Idle")


func _update_animation() -> void:
	if _anim == null:
		return
	if not is_on_floor():
		_play(&"Jump")
	elif Vector2(velocity.x, velocity.z).length() > 0.5:
		_play(&"Run")
	else:
		_play(&"Idle")


## Tracks the state, not current_animation, so a finished one-shot (Jump) is not restarted mid-air.
func _play(clip: StringName) -> void:
	if _anim_state == clip:
		return
	_anim_state = clip
	if _anim.has_animation(clip):
		_anim.play(clip, 0.15)


func _on_sensor_area_entered(area: Area3D) -> void:
	var it := area as Interactable
	if it != null and not _nearby.has(it):
		_nearby.append(it)


func _on_sensor_area_exited(area: Area3D) -> void:
	var it := area as Interactable
	if it != null:
		_nearby.erase(it)


func _refresh_interaction_target() -> void:
	var best: Interactable = null
	if not GameManager.is_input_locked:
		var best_dist: float = INF
		for it: Interactable in _nearby:
			if not it.interact_enabled:
				continue
			var d: float = global_position.distance_squared_to(it.global_position)
			if d < best_dist:
				best_dist = d
				best = it
	if best != _current:
		_current = best
		prompt_changed.emit(_current.get_prompt() if _current != null else "")
