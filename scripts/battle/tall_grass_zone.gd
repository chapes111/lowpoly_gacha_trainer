class_name TallGrassZone
extends Area3D
## Wild encounter volume. While the player walks inside, every `step_distance` metres
## there is an `encounter_chance` roll to start a battle (GameManager.request_wild_battle).
## Size, levels and encounter rate are exported so each patch of grass can differ.

const LAYER_ENCOUNTER: int = 16  # bit value of layer 5
const MASK_PLAYER: int = 2       # bit value of layer 2

@export var zone_size: Vector3 = Vector3(14.0, 3.0, 14.0)
@export_range(0.0, 1.0) var encounter_chance: float = 0.12
@export var step_distance: float = 2.5
@export var min_level: int = 3
@export var max_level: int = 8
@export var cooldown_seconds: float = 5.0
@export var tuft_count: int = 140
@export var tuft_color: Color = Color(0.2, 0.55, 0.18)
@export var patch_color: Color = Color(0.17, 0.4, 0.15)

var _player: PlayerController = null
var _last_pos: Vector3 = Vector3.ZERO
var _distance_accum: float = 0.0
var _cooldown: float = 0.0


func _ready() -> void:
	collision_layer = LAYER_ENCOUNTER
	collision_mask = MASK_PLAYER
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	GameManager.input_lock_changed.connect(_on_input_lock_changed)

	var shape := BoxShape3D.new()
	shape.size = zone_size
	var col := $CollisionShape3D as CollisionShape3D
	col.shape = shape
	col.position = Vector3(0.0, zone_size.y * 0.5, 0.0)
	_build_placeholder_visuals()


func _physics_process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _player == null:
		return
	var pos: Vector3 = _player.global_position
	var moved: float = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
	_last_pos = pos
	if GameManager.is_input_locked or not _player.is_on_floor():
		return
	_distance_accum += moved
	if _distance_accum < step_distance:
		return
	_distance_accum = 0.0
	if _cooldown <= 0.0 and randf() < encounter_chance:
		_trigger_encounter()


func _trigger_encounter() -> void:
	if not GameManager.has_living_party_member():
		GameManager.toast("Your team is exhausted! Heal at the shrine.")
		_cooldown = cooldown_seconds * 2.0
		return
	var species := CreatureDB.pick_weighted_wild()
	if species == null:
		return
	var level: int = randi_range(min_level, max_level)
	_cooldown = cooldown_seconds
	GameManager.request_wild_battle(CreatureInstance.create(species, level))


func _on_body_entered(body: Node3D) -> void:
	var player := body as PlayerController
	if player != null:
		_player = player
		_last_pos = player.global_position
		_distance_accum = 0.0


func _on_body_exited(body: Node3D) -> void:
	if body == _player:
		_player = null


func _on_input_lock_changed(is_locked: bool) -> void:
	if not is_locked:
		_cooldown = cooldown_seconds  # breathing room after any menu/battle closes
		_distance_accum = 0.0


## Placeholder look: a dark ground patch plus a MultiMesh of low-poly grass blades.
## Replace with your own meshes/.glb whenever you like.
func _build_placeholder_visuals() -> void:
	var patch := MeshInstance3D.new()
	var patch_mesh := BoxMesh.new()
	patch_mesh.size = Vector3(zone_size.x, 0.06, zone_size.z)
	patch.mesh = patch_mesh
	patch.position = Vector3(0.0, 0.04, 0.0)
	var patch_mat := StandardMaterial3D.new()
	patch_mat.albedo_color = patch_color
	patch_mat.roughness = 1.0
	patch.material_override = patch_mat
	add_child(patch)

	var blade := PrismMesh.new()
	blade.size = Vector3(0.35, 0.9, 0.05)
	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = tuft_color
	blade_mat.roughness = 1.0
	blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	blade.material = blade_mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blade
	mm.instance_count = tuft_count
	for i: int in tuft_count:
		var pos := Vector3(
			randf_range(-zone_size.x * 0.5, zone_size.x * 0.5),
			0.45,
			randf_range(-zone_size.z * 0.5, zone_size.z * 0.5)
		)
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, randf() * TAU), pos))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
