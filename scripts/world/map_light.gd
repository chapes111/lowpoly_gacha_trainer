class_name MapLight
extends Node
## A map's own light and fog, in two settings (dim and bright; tools/maps/<id>.py LIGHTS, written by
## tools/generate_world.py as this node's values). Applies the chosen one to the map's WorldEnvironment and Sun and to
## the fill light on characters, which goes back to its own value when the map is left. F1 switches.

const GROUP: StringName = &"map_light"

## The F1 switch, kept across map changes. Session only.
static var bright: bool = false

@export var dim_environment: Environment
@export var dim_sun_color: Color = Color.WHITE
@export var dim_sun_energy: float = 0.4
@export var dim_character_energy: float = 0.5
@export var bright_environment: Environment
@export var bright_sun_color: Color = Color.WHITE
@export var bright_sun_energy: float = 0.7
@export var bright_character_energy: float = 0.4

var _character_light: DirectionalLight3D = null
var _character_energy: float = 0.0


func _ready() -> void:
	add_to_group(GROUP)
	apply.call_deferred()  # the player (and its light) may not be there yet


func apply() -> void:
	if not is_inside_tree():
		return
	var world := get_parent().get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	if world != null:
		world.environment = bright_environment if bright else dim_environment
	var sun := get_parent().get_node_or_null(^"Sun") as DirectionalLight3D
	if sun != null:
		sun.light_color = bright_sun_color if bright else dim_sun_color
		sun.light_energy = bright_sun_energy if bright else dim_sun_energy
	if _character_light == null:
		var player := get_tree().get_first_node_in_group(&"player")
		if player != null:
			_character_light = player.get_node_or_null(^"CameraRig/CharacterLight") as DirectionalLight3D
			if _character_light != null:
				_character_energy = _character_light.light_energy
	if _character_light != null:
		_character_light.light_energy = bright_character_energy if bright else dim_character_energy


func _exit_tree() -> void:
	if is_instance_valid(_character_light):
		_character_light.light_energy = _character_energy
