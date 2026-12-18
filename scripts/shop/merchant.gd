class_name Merchant
extends Interactable
## Town merchant stall that opens the shop. Owns its ShopUI child.

@onready var _ui: ShopUI = $ShopUI


func _ready() -> void:
	super._ready()
	add_to_group(&"merchant")


func _on_interact(_player: PlayerController) -> void:
	_ui.open()


func get_shop() -> ShopUI:
	return _ui
