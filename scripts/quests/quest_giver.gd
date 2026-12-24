class_name QuestGiver
extends Interactable
## A quest NPC from an NpcData: model (ModelSlot, coloured capsule fallback), name, and a "!"/"?" marker over its head.
## Press E: sends npc_talked (TALK objectives), then opens the shared QuestDialog. Placed by tools/generate_world.py.

## Marker and name only show this close (they never flash).
const MARKER_RANGE: float = 40.0
## The idle animation only runs this close (a far one cost about 0.5 ms of CPU a frame each).
const ANIM_RANGE: float = 60.0
const ANIM_CHECK_SECONDS: float = 0.5
const COLOR_YELLOW: Color = Color(1.0, 0.82, 0.1)
const COLOR_GREY: Color = Color(0.62, 0.62, 0.62)

@export var npc: NpcData

var marker: Label3D
var name_label: Label3D
var _quests: QuestManager
var _anim: AnimationPlayer
var _anim_check: float = 0.0


func _ready() -> void:
	super._ready()
	add_to_group(&"quest_giver")
	prompt_text = "Talk to %s" % npc.display_name if npc != null else "Talk"
	_build()
	marker.visible = false
	_connect.call_deferred()  # in main.tscn the givers come before the QuestManager


func _connect() -> void:
	_quests = get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	if _quests != null:
		_quests.quest_changed.connect(func(_id: StringName) -> void: refresh_marker())
	refresh_marker()


func get_npc_id() -> StringName:
	return npc.npc_id if npc != null else &""


func _build() -> void:
	var talk := CollisionShape3D.new()  # the [E] range
	var sphere := SphereShape3D.new()
	sphere.radius = 2.2
	talk.shape = sphere
	talk.position.y = 1.0
	add_child(talk)
	var body := StaticBody3D.new()  # people don't walk through them
	body.name = "Body"
	var cap := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	cap.shape = capsule
	cap.position.y = 0.9
	body.add_child(cap)
	add_child(body)
	var placeholder := MeshInstance3D.new()
	placeholder.name = "Placeholder"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.35
	mesh.height = 1.8
	mesh.radial_segments = 10
	mesh.rings = 3
	placeholder.mesh = mesh
	placeholder.position.y = 0.9
	var mat := StandardMaterial3D.new()
	mat.albedo_color = npc.placeholder_color if npc != null else Color(0.6, 0.5, 0.4)
	mat.roughness = 1.0
	placeholder.material_override = mat
	add_child(placeholder)
	var slot := ModelSlot.new()
	slot.name = "ModelSlot"
	slot.asset_id = npc.model_id if npc != null else &""
	slot.skin_tone = npc.skin_tone if npc != null else Color(0, 0, 0, 0)
	slot.placeholder_names = PackedStringArray(["Placeholder"])
	add_child(slot)
	_play_idle(slot)
	name_label = _label(npc.display_name if npc != null else "", 40, 2.25, Color(1.0, 0.95, 0.75))
	name_label.name = "NameLabel"
	marker = _label("", 120, 2.75, COLOR_YELLOW)
	marker.name = "Marker"
	marker.outline_size = 18


func _label(text: String, font_size: int, height: float, col: Color) -> Label3D:
	var label := NameplateLabel.new()  # its size on screen is clamped: no giant names with the camera close
	label.text = text
	label.render_priority = 1  # drawn over the trainer's own name
	label.font_size = font_size
	label.pixel_size = 0.005
	label.modulate = col
	label.outline_modulate = Color(0.1, 0.07, 0.04)
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.position.y = height
	label.visibility_range_end = MARKER_RANGE
	add_child(label)
	return label


func _play_idle(slot: Node) -> void:
	_anim = slot.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null and _anim.has_animation(&"Idle"):
		_anim.get_animation(&"Idle").loop_mode = Animation.LOOP_LINEAR
		_anim.play(&"Idle")
		_anim.active = false  # _process turns it on near the player
	else:
		_anim = null
		set_process(false)


func _process(delta: float) -> void:
	_anim_check -= delta
	if _anim_check > 0.0:
		return
	_anim_check = ANIM_CHECK_SECONDS
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	_anim.active = player != null and player.global_position.distance_squared_to(global_position) < ANIM_RANGE * ANIM_RANGE


func is_animating() -> bool:
	return _anim != null and _anim.active


## "!" or "?", yellow or grey, from QuestManager.marker_for; nothing when no quest involves this NPC.
func refresh_marker() -> void:
	var m := _quests.marker_for(get_npc_id()) if _quests != null else QuestRules.Marker.NONE
	marker.visible = m != QuestRules.Marker.NONE
	marker.text = "?" if m == QuestRules.Marker.READY or m == QuestRules.Marker.ACTIVE else "!"
	marker.modulate = COLOR_YELLOW if m == QuestRules.Marker.READY or m == QuestRules.Marker.AVAILABLE else COLOR_GREY


func get_marker() -> QuestRules.Marker:
	return _quests.marker_for(get_npc_id()) if _quests != null else QuestRules.Marker.NONE


func _on_interact(_player: PlayerController) -> void:
	GameManager.emit_event(&"npc_talked", {"npc_id": get_npc_id()})
	var dialog := get_tree().get_first_node_in_group(&"quest_dialog") as QuestDialog
	if dialog != null:
		dialog.open_for(npc)
