class_name Gate
extends Area3D
## The trigger of a GateData (tools/generate_world.py puts one per gate in the map scene, with its arch and barrier).
## The trainer walking in asks the MapManager to travel; it fires again only after the trainer has left it. The
## "Barrier" child (logs across the road) shows while the gate is shut.

@export var gate_id: StringName

var data: GateData = null
var _armed: bool = true
var _barrier: Node3D = null


func _ready() -> void:
	var map := MapRoot.data_of(self)
	data = map.get_gate(gate_id) if map != null else null
	collision_layer = 0
	collision_mask = 2  # the trainer
	monitorable = false
	if data != null:
		var shape := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = data.radius
		cyl.height = 6.0
		shape.shape = cyl
		shape.position.y = 2.0
		add_child(shape)
	_barrier = get_node_or_null(^"Barrier") as Node3D
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	GameManager.game_event.connect(_on_game_event)
	refresh()


func _on_game_event(_id: StringName, _data: Dictionary) -> void:
	refresh()


## Shows the barrier while the gate is shut.
func refresh() -> void:
	if _barrier != null and data != null:
		_barrier.visible = not data.is_open()


func _on_body_entered(body: Node3D) -> void:
	if not (body is PlayerController) or not _armed or data == null:
		return
	_armed = false
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	if maps != null:
		maps.request_travel(self)


func _on_body_exited(body: Node3D) -> void:
	if body is PlayerController:
		_armed = true
