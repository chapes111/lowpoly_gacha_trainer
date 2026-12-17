class_name CreatureView
extends SubViewportContainer
## A small 3D stage showing one creature's model (CreatureData.model_scene) in the battle screen.
## Each view has its own World3D, camera and light. Models are scaled to fit, stood on the
## stage floor and turned towards the opponent. Plays Idle, a hit reaction when HP drops,
## and Death on fainting (Quaternius clip names; missing clips are skipped).
## With no model_scene it draws nothing, so the panel's colour shows through.

## Tallest/widest a model may be, in stage units (the camera frames about 2 units).
const FIT_SIZE: float = 1.7
## How far the model turns from facing the camera towards its opponent.
const TURN_DEGREES: float = 40.0
const IDLE_CLIPS: Array[StringName] = [&"Idle", &"Flying_Idle"]
const HIT_CLIPS: Array[StringName] = [&"HitRecieve", &"HitReact"]
const DEATH_CLIPS: Array[StringName] = [&"Death"]

## True for the player's side (left): the model turns right, towards the wild creature.
var faces_right: bool = true

var _viewport: SubViewport
var _stage: Node3D
var _model: Node3D = null
var _anim: AnimationPlayer = null
var _shown: CreatureInstance = null
var _last_hp: int = -1


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.8, 0.75)
	env.ambient_light_energy = 0.9
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.9, 0.75)
	sun.light_energy = 1.2
	sun.rotation_degrees = Vector3(-40.0, 30.0, 0.0)
	_viewport.add_child(sun)

	var camera := Camera3D.new()
	camera.fov = 35.0
	camera.position = Vector3(0.0, 1.35, 3.6)  # looks at ~0.85 m: frames 0..1.7 with margin
	camera.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	camera.current = true
	_viewport.add_child(camera)

	_stage = Node3D.new()
	_viewport.add_child(_stage)


func has_model() -> bool:
	return _model != null


## Shows `inst`, swapping the model only when the creature changes. Call after every HP change.
func show_creature(inst: CreatureInstance) -> void:
	if inst != _shown:
		_shown = inst
		_last_hp = inst.current_hp
		_load_model(inst.data.model_scene)
		if inst.is_fainted():
			_play_first(DEATH_CLIPS)
		return
	if inst.current_hp < _last_hp:
		_play_first(DEATH_CLIPS if inst.is_fainted() else HIT_CLIPS)
	elif inst.current_hp > _last_hp:
		_play_first(IDLE_CLIPS)  # healed or revived
	_last_hp = inst.current_hp


func _load_model(scene: PackedScene) -> void:
	if _model != null:
		_model.queue_free()
		_model = null
		_anim = null
	if scene == null:
		return
	var model := scene.instantiate() as Node3D
	if model == null:
		return
	_stage.add_child(model)
	ModelSlot.bind_skins(model)
	# Fit: scale the largest dimension to FIT_SIZE, centre on x/z, stand on y = 0.
	var box := _local_aabb(model)
	var largest: float = maxf(box.size.y, maxf(box.size.x, box.size.z))
	var s: float = FIT_SIZE / maxf(largest, 0.001)
	model.scale = Vector3.ONE * s
	var centre := box.get_center()
	# Models face +Z (towards the camera); turn them towards the other side of the screen.
	model.rotation.y = deg_to_rad(TURN_DEGREES if faces_right else -TURN_DEGREES)
	var offset := model.basis * Vector3(-centre.x, -box.position.y, -centre.z)
	model.position = offset
	_model = model

	_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null:
		for clip: StringName in IDLE_CLIPS:
			if _anim.has_animation(clip):
				_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		_anim.animation_finished.connect(_on_animation_finished)
		_play_first(IDLE_CLIPS)


func _on_animation_finished(clip: StringName) -> void:
	if HIT_CLIPS.has(clip):
		_play_first(IDLE_CLIPS)  # Death is left holding its last frame


func _play_first(clips: Array[StringName]) -> void:
	if _anim == null:
		return
	for clip: StringName in clips:
		if _anim.has_animation(clip):
			_anim.play(clip, 0.12)
			return


## Bounds of every mesh under `root`, in root's own (unscaled) space, rest pose.
## Walks parent transforms by hand so it works before the view is inside the tree.
func _local_aabb(root: Node3D) -> AABB:
	var acc := AABB()
	var has := false
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != root and n != null:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b := xf * mi.get_aabb()
		acc = acc.merge(b) if has else b
		has = true
	return acc
