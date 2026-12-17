class_name Interactable
extends Area3D
## Base class for anything the player can press [E] on (slot machines, shrine, ...).
## Lives on physics layer 4 ("interactable"); the player's InteractionSensor detects it.

signal interacted(player: PlayerController)

const LAYER_INTERACTABLE: int = 8  # bit value of layer 4

@export var prompt_text: String = "Interact"
@export var interact_enabled: bool = true


func _ready() -> void:
	collision_layer = LAYER_INTERACTABLE
	collision_mask = 0
	monitoring = false
	monitorable = true


func get_prompt() -> String:
	return "[E] %s" % prompt_text


func interact(player: PlayerController) -> void:
	if not interact_enabled:
		return
	interacted.emit(player)
	_on_interact(player)


## Override in subclasses.
func _on_interact(_player: PlayerController) -> void:
	pass
