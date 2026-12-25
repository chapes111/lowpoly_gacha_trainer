class_name TravelConfirm
extends ModalUI
## "Travel to Larkhaven, Lv 18–20?" with Travel / Stay (Esc = Stay). Built by MapManager; `answered` says which.

signal answered(travel: bool)

var title_label: Label
## The team going into a dungeon, or what leaving one does; hidden when there is nothing to say.
var details_label: Label
var travel_button: Button
var stay_button: Button
var _answered: bool = false


func _ready() -> void:
	super._ready()
	layer = 13


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay(Color(0.0, 0.0, 0.0, 0.35))
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.custom_minimum_size = Vector2(420.0, 0.0)
	panel.add_child(col)
	title_label = UIKit.make_label("", 22, Color(1.0, 0.9, 0.62), true)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title_label)
	details_label = UIKit.make_label("", 17, Color(0.9, 0.86, 0.76), true)
	details_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(details_label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	travel_button = UIKit.make_button("Travel")
	travel_button.pressed.connect(_answer.bind(true))
	row.add_child(travel_button)
	stay_button = UIKit.make_button("Stay")
	stay_button.pressed.connect(_answer.bind(false))
	row.add_child(stay_button)


## Asks about travelling to `destination` (the map's name with its level band).
func ask(destination: String, details: String = "") -> void:
	title_label.text = "Travel to %s?" % destination
	details_label.text = details
	details_label.visible = not details.is_empty()
	_answered = false
	open()


func _answer(travel: bool) -> void:
	if _answered:
		return
	_answered = true
	close()
	answered.emit(travel)


## Esc closes the dialog: that is "Stay".
func _on_closed() -> void:
	if not _answered:
		_answered = true
		answered.emit(false)
