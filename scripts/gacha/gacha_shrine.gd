class_name GachaShrine
extends Interactable
## Town shrine that opens the summoning UI. Owns its GachaUI child.

@onready var _ui: GachaUI = $GachaUI
@onready var _crystal: Node3D = $Crystal

var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	_crystal.rotation.y += delta * 1.2
	_crystal.position.y = 2.3 + sin(_time * 1.6) * 0.15


func _on_interact(_player: PlayerController) -> void:
	_ui.open()
