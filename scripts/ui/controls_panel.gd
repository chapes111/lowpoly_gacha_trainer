class_name ControlsPanel
extends ModalUI
## Full-size key list. Opens from the start/pause menu, or with H in game (ignored while any modal is open).
## CONTROLS is the one key list: the HUD hint line is built from it too.

const CONTROLS: Array[Array] = [
	["WASD", "Move"],
	["Space", "Jump"],
	["Left click", "Mouse look (Esc frees the mouse)"],
	["Hold right mouse", "Look around and steer"],
	["Mouse wheel", "Zoom"],
	["E", "Interact"],
	["P", "Party"],
	["L", "Quest log"],
	["M", "World map (right-click sets a waypoint)"],
	["- / =", "Minimap zoom"],
	["Shift+M", "Mute"],
	["H", "Controls"],
	["Tab / Shift+Tab", "Next / previous target"],
	["1-6", "Your creature's abilities: face your target (hold right mouse to turn)"],
	["Z / X / C", "Fight with your 1st / 2nd / 3rd party creature (not during combat)"],
	["T", "Throw an orb at the target (again to cancel)"],
	["Esc", "Clear target / Menu"],
	["F1", "Debug panel"],
]

## Short form for the HUD's bottom hint line.
const HINT_KEYS: Array[String] = ["WASD", "Hold right mouse", "E", "P", "L", "M", "H", "Tab / Shift+Tab", "Esc"]


static func hint_text() -> String:
	var parts: PackedStringArray = []
	for row: Array in CONTROLS:
		if HINT_KEYS.has(String(row[0])):
			parts.append("%s %s" % [row[0], String(row[1]).to_lower().get_slice(" (", 0)])
	return "  |  ".join(parts)


func _ready() -> void:
	super._ready()
	layer = 31
	add_to_group(&"controls_panel")


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.custom_minimum_size = Vector2(560.0, 0.0)
	panel.add_child(col)
	col.add_child(UIKit.make_label("Controls", 30, UIKit.COLOR_GOLD, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	for row: Array in CONTROLS:
		grid.add_child(UIKit.make_label(String(row[0]), 20, UIKit.COLOR_GOLD))
		grid.add_child(UIKit.make_label(String(row[1]), 20))
	var close_button := UIKit.make_button("Close", Vector2(160.0, 44.0))
	close_button.name = "CloseButton"
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(close)
	col.add_child(close_button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"controls") and not event.is_echo():
		if is_open:
			close()
			get_viewport().set_input_as_handled()
		elif not GameManager.is_input_locked:
			open()
			get_viewport().set_input_as_handled()
		return
	super._unhandled_input(event)
