class_name ModalUI
extends CanvasLayer
## Base class for full-screen overlays (slots, shrine, battle).
## open()/close() lock player input through GameManager. Esc closes unless can_close is false.

signal closed

var is_open: bool = false
## Set false during animations/battles to block Esc and close().
var can_close: bool = true
## Play ui_open / ui_close (BattleUI turns this off so battles don't sound like menus).
var menu_sounds: bool = true


func _ready() -> void:
	layer = 10
	visible = false
	_build_ui()


func open() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	GameManager.push_ui_lock()
	if menu_sounds:
		AudioManager.play_sfx(&"ui_open", -6.0)
	_on_opened()


func close() -> void:
	if not is_open or not can_close:
		return
	is_open = false
	visible = false
	get_viewport().gui_release_focus()  # a menu field must not keep eating the number keys
	GameManager.pop_ui_lock()
	if menu_sounds:
		AudioManager.play_sfx(&"ui_close", -6.0)
	_on_closed()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if is_open and can_close and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


## Override: create Control nodes and add them to `self`.
func _build_ui() -> void:
	pass


func _on_opened() -> void:
	pass


func _on_closed() -> void:
	pass
