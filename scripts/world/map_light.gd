class_name MapLight
extends Node
## A map's own light and fog (tools/maps/<id>.py LIGHT, written by tools/generate_world.py as this node's values):
## its WorldEnvironment and Sun come with the map; this sets the fill light on characters, which goes back to its own
## value when the map is left.

@export var character_energy: float = 0.5

var _character_light: DirectionalLight3D = null
var _character_energy: float = 0.0


func _ready() -> void:
	apply.call_deferred()  # the player (and its light) may not be there yet


func apply() -> void:
	if not is_inside_tree() or _character_light != null:
		return
	var player := get_tree().get_first_node_in_group(&"player")
	if player == null:
		return
	_character_light = player.get_node_or_null(^"CameraRig/CharacterLight") as DirectionalLight3D
	if _character_light != null:
		_character_energy = _character_light.light_energy
		_character_light.light_energy = character_energy


func _exit_tree() -> void:
	if is_instance_valid(_character_light):
		_character_light.light_energy = _character_energy
