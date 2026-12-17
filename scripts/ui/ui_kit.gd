class_name UIKit
extends RefCounted
## Tiny helpers so the code-built UIs stay short and share one look.
## Re-skin everything here (or swap for a Theme resource later).

const COLOR_PANEL: Color = Color(0.11, 0.08, 0.06, 0.97)
const COLOR_BORDER: Color = Color(0.78, 0.6, 0.25)
const COLOR_GOLD: Color = Color(1.0, 0.85, 0.4)
const COLOR_DIM: Color = Color(0.0, 0.0, 0.0, 0.6)


static func make_label(
	text: String,
	font_size: int = 18,
	color: Color = Color.WHITE,
	centered: bool = false
) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if centered:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


static func make_button(text: String, min_size: Vector2 = Vector2(150.0, 42.0)) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_play_click)
	return button


static func _play_click() -> void:
	AudioManager.play_sfx(&"ui_click", -4.0)


static func make_panel(bg: Color = COLOR_PANEL, padding: int = 18) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = COLOR_BORDER
	style.set_corner_radius_all(10)
	style.set_border_width_all(3)
	style.set_content_margin_all(padding)
	panel.add_theme_stylebox_override("panel", style)
	return panel


static func make_flat_style(bg: Color, radius: int = 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(radius)
	return style


## Full-screen darkened backdrop that also blocks clicks to the world.
static func make_dim_overlay(color: Color = COLOR_DIM) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_STOP
	return rect


static func make_center_container() -> CenterContainer:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	return center


static func clear_children(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()
