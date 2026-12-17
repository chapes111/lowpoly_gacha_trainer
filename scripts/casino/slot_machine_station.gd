class_name SlotMachineStation
extends Interactable
## Tavern slot machine. Owns its own SlotMachineUI child (see slot_machine_station.tscn).

@onready var _ui: SlotMachineUI = $SlotMachineUI


func _on_interact(_player: PlayerController) -> void:
	_ui.open()
