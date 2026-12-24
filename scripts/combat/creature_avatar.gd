class_name CreatureAvatar
extends CharacterBody3D
## The body of one creature of the active trio (`slot` 0-2). Follows the trainer while exploring; in a fight the
## one you control moves with WASD relative to the camera (Locomotion, like the trainer) and the others are
## COMPANIONs, sent to `goal` and turned to `face_at` by their AI. A fainted one lies DOWN. Living ones are in group
## "mob_target" (the only thing wild mobs aggro on: the trainer can't be attacked). Mirrors the trainer's
## visibility (hidden during the summon cinematic) and snaps back to the trainer on respawn and teleport.
## Placeholder: a capsule tinted with the species colour; the species model replaces it when present.

enum Mode { FOLLOW, CONTROLLED, COMPANION, DOWN }

## Where each slot stands when it snaps to the trainer.
const SNAP_OFFSETS: Array[Vector3] = [Vector3(1.2, 0.0, 1.5), Vector3(-1.2, 0.0, 1.5), Vector3(0.0, 0.0, 2.8)]

var slot: int = 0
var mode: Mode = Mode.FOLLOW
## COMPANION: where to walk (stands still within 0.3 m) and what to look at while standing.
var goal: Vector3 = Vector3.ZERO
var face_at: Node3D = null
var creature: CreatureInstance = null
var trainer: PlayerController = null
var rig: CameraRig = null
## The move input this physics frame (zero when not controlled or locked). Moving cancels casts.
var input_dir: Vector2 = Vector2.ZERO

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
## Physics ticks to stand still after snap_to_trainer().
var _settle: int = 0
var _pivot: Node3D
var _placeholder: MeshInstance3D
var _placeholder_mat: StandardMaterial3D
var _model: Node3D = null
## Longest side of the companion's model at model_scale 1 (CreatureData.model_scale scales it).
const FIT_SIZE: float = 1.2
var _anim: AnimationPlayer = null
var _anim_clip: StringName = &""
## An attack, cast or death clip is playing: walk and idle wait for it.
var _one_shot: bool = false
var _species: CreatureData = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps mirroring the trainer's visibility while menus lock input
	collision_layer = 32  # layer 6 "creature"
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.1
	shape.shape = capsule
	shape.position.y = 0.55
	add_child(shape)
	_pivot = Node3D.new()
	_pivot.name = "ModelPivot"
	add_child(_pivot)
	_placeholder = MeshInstance3D.new()
	_placeholder.name = "Placeholder"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.4
	mesh.height = 1.1
	_placeholder.mesh = mesh
	_placeholder.position.y = 0.55
	_placeholder_mat = StandardMaterial3D.new()
	_placeholder.material_override = _placeholder_mat
	_pivot.add_child(_placeholder)
	add_to_group(&"creature_avatar")


func setup(p_trainer: PlayerController, p_rig: CameraRig) -> void:
	trainer = p_trainer
	rig = p_rig
	trainer.respawned.connect(snap_to_trainer)
	trainer.teleported.connect(snap_to_trainer)
	snap_to_trainer()


## Shows `inst` (null hides the avatar and takes it out of "mob_target").
func set_creature(inst: CreatureInstance) -> void:
	creature = inst
	_one_shot = false
	_pivot.rotation.z = 0.0
	if mode == Mode.DOWN:
		mode = Mode.FOLLOW
	if inst == null:
		remove_from_group(&"mob_target")
		visible = false
		return
	add_to_group(&"mob_target")
	_placeholder_mat.albedo_color = inst.data.placeholder_color
	if inst.data != _species:
		_species = inst.data
		if _model != null:
			_model.queue_free()
			_model = null
			_anim = null
		_model = CreatureModel.instance_species(inst.data, FIT_SIZE)
		_placeholder.visible = _model == null
		if _model != null:
			_pivot.add_child(_model)
			_anim = CreatureModel.find_animation_player(_model)
			if _anim != null:
				for list: Array[StringName] in [CreatureModel.IDLE_CLIPS, CreatureModel.MOVE_CLIPS]:
					var clip: StringName = CreatureModel.first_clip(_anim, list)
					if clip != &"":
						_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_anim_clip = &""


## The species model (null while the placeholder shows): WorldCombat flashes and tints it.
func model() -> Node3D:
	return _model


## The creature fainted: it lies where it fell and mobs ignore it until the fight is over.
func fall() -> void:
	mode = Mode.DOWN
	velocity = Vector3.ZERO
	remove_from_group(&"mob_target")
	if not _play_one_shot(CreatureModel.DEATH_CLIPS):
		_pivot.rotation.z = PI * 0.5


## Next to the trainer (behind and to the side), standing still.
func snap_to_trainer() -> void:
	if trainer == null:
		return
	var from: Vector3 = trainer.global_position
	var at: Vector3 = from + SNAP_OFFSETS[slot]
	at.y += WorldTerrain.height_at(at.x, at.z) - WorldTerrain.height_at(from.x, from.z)  # 0 on flat ground
	global_position = at
	velocity = Vector3.ZERO
	_settle = PlayerController.SETTLE_TICKS


## Turns the creature to look at `pos` at once (snaps; used when control is handed over and by tests).
func face_towards(pos: Vector3) -> void:
	var to := Vector3(pos.x - global_position.x, 0.0, pos.z - global_position.z)
	if to.length_squared() > 0.0001:
		_pivot.rotation.y = atan2(to.x, to.z)


## The way the creature faces (models face +Z), flat.
func forward() -> Vector3:
	return Vector3(sin(_pivot.rotation.y), 0.0, cos(_pivot.rotation.y))


func play_attack() -> void:
	_play_one_shot(CreatureModel.ATTACK_CLIPS)


## A friendly ability (heal, guard, burst).
func play_cast() -> void:
	_play_one_shot(CreatureModel.CHEER_CLIPS)


func _play_one_shot(clips: Array[StringName]) -> bool:
	var clip: StringName = CreatureModel.first_clip(_anim, clips)
	if clip == &"":
		return false
	_anim_clip = clip
	_one_shot = true
	_anim.play(clip, 0.1)
	return true


func _process(_delta: float) -> void:
	if trainer != null:
		visible = creature != null and trainer.visible


func _physics_process(delta: float) -> void:
	input_dir = Vector2.ZERO
	if _settle > 0:
		_settle -= 1  # after a snap (see PlayerController.SETTLE_TICKS)
		return
	if trainer == null or creature == null or GameManager.is_input_locked:
		return
	var dir := Vector3.ZERO
	var speed: float = CombatConfig.AVATAR_SPEED
	if mode == Mode.DOWN:
		Locomotion.accelerate(self, Vector3.ZERO, 0.0, 40.0, _gravity, delta)
		move_and_slide()
		return
	if mode == Mode.CONTROLLED:
		input_dir = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		dir = Locomotion.move_dir(input_dir, rig.yaw)
	elif mode == Mode.COMPANION:
		var way := Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
		if way.length() > 0.3:
			dir = way.normalized()
			speed = minf(speed, way.length() * 4.0)
	else:
		var to := Vector3(trainer.global_position.x - global_position.x, 0.0, trainer.global_position.z - global_position.z)
		var dist: float = to.length()
		if dist > 25.0:
			snap_to_trainer()
			return
		if dist > CombatConfig.FOLLOW_DISTANCE + 0.6 * float(slot):
			dir = to / dist
			speed = minf(CombatConfig.AVATAR_SPEED * 1.2, dist * 2.5)
	var walk: Vector3 = dir * speed
	if mode != Mode.CONTROLLED:
		var push := _separation()
		if push.length() > CombatConfig.MOB_SEPARATION_DEADZONE:
			walk += push * CombatConfig.MOB_SEPARATION_SPEED
	Locomotion.accelerate(self, walk, 1.0, 40.0, _gravity, delta)
	# Creature models face +Z (the trainer's face -Z), so turn towards the walk direction directly.
	var facing: float = _pivot.rotation.y
	if mode == Mode.CONTROLLED and rig.is_steering:
		facing = rig.yaw + PI
	elif dir != Vector3.ZERO:
		facing = atan2(dir.x, dir.z)
	elif mode == Mode.COMPANION and face_at != null and is_instance_valid(face_at):
		facing = atan2(face_at.global_position.x - global_position.x, face_at.global_position.z - global_position.z)
	_pivot.rotation.y = lerp_angle(_pivot.rotation.y, facing, clampf(12.0 * delta, 0.0, 1.0))
	move_and_slide()
	_update_animation()


## Keeps the trio from standing inside each other.
func _separation() -> Vector3:
	var push := Vector3.ZERO
	for node: Node in get_tree().get_nodes_in_group(&"mob_target"):
		var other := node as CreatureAvatar
		if other != null and other != self:
			push += Locomotion.push_away(global_position, other.global_position, CombatConfig.MOB_SEPARATION, slot)
	return push.limit_length(1.0)


func _update_animation() -> void:
	if _anim == null:
		return
	var moving: bool = Vector2(velocity.x, velocity.z).length() > 0.5
	if _one_shot and _anim.is_playing() and _anim.current_animation == _anim_clip:
		return
	_one_shot = false
	var clip: StringName = CreatureModel.first_clip(_anim, CreatureModel.MOVE_CLIPS if moving else CreatureModel.IDLE_CLIPS)
	if clip != &"" and clip != _anim_clip:
		_anim_clip = clip
		_anim.play(clip, 0.15)
