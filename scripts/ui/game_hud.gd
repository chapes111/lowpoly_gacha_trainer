class_name GameHUD
extends CanvasLayer
## Always-on overlay: token count, pity, interaction prompt, toasts, control hints, the minimap.

## The toast strip stays this far from both sides, so it never runs under the minimap.
const TOAST_SIDE_MARGIN: float = Minimap.SIZE + Minimap.MARGIN * 2.0

## Holds the onboarding goal tracker panel under the stats (empty when no goal is active).
var tracker_slot: VBoxContainer
var _tokens_label: Label
var _items_label: Label
var _pity_label: Label
var _roster_label: Label
var _prompt_label: Label
var test_label: Label
var _toast_label: Label
var _toast_tween: Tween
var _banner_label: Label
var _banner_subtitle: Label
var _banner_tween: Tween
## Round map, top right (scripts/map/minimap.gd).
var minimap: Minimap


func _ready() -> void:
	layer = 5
	add_to_group(&"hud")  # SummonCinematic hides it during the sequence
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top-left stats panel
	# Left column: stats panel, then a slot for the onboarding goal tracker (filled by Onboarding).
	var left := VBoxContainer.new()
	left.position = Vector2(16.0, 16.0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation", 8)
	root.add_child(left)
	var stats := UIKit.make_panel(Color(0.08, 0.06, 0.05, 0.8), 10)
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(stats)
	tracker_slot = VBoxContainer.new()
	tracker_slot.name = "TrackerSlot"
	tracker_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(tracker_slot)
	var col := VBoxContainer.new()
	stats.add_child(col)
	_tokens_label = UIKit.make_label("", 20, UIKit.COLOR_GOLD)
	col.add_child(_tokens_label)
	_items_label = UIKit.make_label("", 13, Color(0.75, 0.88, 1.0))
	col.add_child(_items_label)
	_pity_label = UIKit.make_label("", 14, Color(0.8, 0.7, 1.0))
	col.add_child(_pity_label)
	_roster_label = UIKit.make_label("", 14, Color(0.85, 0.85, 0.85))
	col.add_child(_roster_label)

	# Interaction prompt (bottom centre)
	_prompt_label = UIKit.make_label("", 24, Color.WHITE, true)
	_anchor_strip(_prompt_label, false, -154.0, -116.0)  # above the hotbar
	_prompt_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_prompt_label.add_theme_constant_override("outline_size", 8)
	root.add_child(_prompt_label)

	# Toast (top centre)
	test_label = UIKit.make_label("TEST: not saving", 16, Color(1.0, 0.55, 0.4), true)
	_anchor_strip(test_label, true, 2.0, 22.0)
	test_label.add_theme_color_override("font_outline_color", Color.BLACK)
	test_label.add_theme_constant_override("outline_size", 8)
	test_label.visible = false
	root.add_child(test_label)
	_toast_label = UIKit.make_label("", 20, UIKit.COLOR_GOLD, true)
	_anchor_strip(_toast_label, true, 24.0, 64.0)
	_toast_label.offset_left = TOAST_SIDE_MARGIN  # centred, clear of the minimap on the right
	_toast_label.offset_right = -TOAST_SIDE_MARGIN
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast_label.add_theme_constant_override("outline_size", 8)
	_toast_label.modulate.a = 0.0
	root.add_child(_toast_label)

	# Zone banner (big gold text, WoW style)
	_banner_label = UIKit.make_label("", 48, Color(1.0, 0.82, 0.3), true)
	_anchor_strip(_banner_label, true, 110.0, 180.0)
	_banner_label.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0))
	_banner_label.add_theme_constant_override("outline_size", 12)
	_banner_label.modulate.a = 0.0
	root.add_child(_banner_label)
	_banner_subtitle = UIKit.make_label("", 22, Color(1.0, 0.92, 0.7), true)
	_anchor_strip(_banner_subtitle, true, 172.0, 204.0)
	_banner_subtitle.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0))
	_banner_subtitle.add_theme_constant_override("outline_size", 8)
	_banner_subtitle.modulate.a = 0.0
	root.add_child(_banner_subtitle)

	minimap = Minimap.new()
	root.add_child(minimap)

	# Controls hint (bottom left)
	var hint := UIKit.make_label(
		ControlsPanel.hint_text(),
		13, Color(1.0, 1.0, 1.0, 0.7)
	)
	_anchor_strip(hint, false, -30.0, -6.0)  # under the hotbar (CombatHUD.BOTTOM_GAP)
	hint.offset_left = 16.0
	root.add_child(hint)

	GameManager.tokens_changed.connect(_on_tokens_changed)
	GameManager.inventory_changed.connect(_on_inventory_changed)
	GameManager.pity_changed.connect(_on_pity_changed)
	GameManager.roster_changed.connect(_on_roster_changed)
	GameManager.toast_requested.connect(show_toast)
	GameManager.test_mode_changed.connect(_on_test_mode_changed)
	_on_test_mode_changed(GameManager.test_mode)
	_on_tokens_changed(GameManager.get_tokens())
	_on_inventory_changed()
	_on_pity_changed(GameManager.get_pity())
	_on_roster_changed()


## Stretches a label across the full screen width, pinned to the top or bottom edge.
func _anchor_strip(label: Label, at_top: bool, offset_a: float, offset_b: float) -> void:
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = 0.0 if at_top else 1.0
	label.anchor_bottom = 0.0 if at_top else 1.0
	label.offset_left = 0.0
	label.offset_right = 0.0
	label.offset_top = offset_a
	label.offset_bottom = offset_b
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _on_test_mode_changed(active: bool) -> void:
	test_label.visible = active


func set_prompt(text: String) -> void:
	_prompt_label.text = text


## Fades the zone name (and an optional subtitle such as "Lv 8-14") in, holds, then fades out.
func show_zone_banner(zone_name: String, subtitle: String = "") -> void:
	minimap.set_area_name(zone_name)
	_banner_label.text = zone_name
	_banner_subtitle.text = subtitle
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_label.modulate.a = 0.0
	_banner_subtitle.modulate.a = 0.0
	_banner_tween.tween_property(_banner_label, "modulate:a", 1.0, 0.6)
	_banner_tween.parallel().tween_property(_banner_subtitle, "modulate:a", 1.0, 0.6)
	_banner_tween.tween_interval(2.4)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 1.0)
	_banner_tween.parallel().tween_property(_banner_subtitle, "modulate:a", 0.0, 1.0)


func get_banner_text() -> String:
	return _banner_label.text


func get_banner_subtitle() -> String:
	return _banner_subtitle.text


func show_toast(message: String) -> void:
	_toast_label.text = message
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_label.modulate.a = 1.0
	_toast_tween.tween_interval(2.5)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.6)


func _on_tokens_changed(amount: int) -> void:
	_tokens_label.text = "Tokens: %d" % amount


func _on_pity_changed(value: int) -> void:
	_pity_label.text = "Summon pity: %d / %d" % [value, GachaSystem.PITY_LIMIT]


func _on_roster_changed() -> void:
	_roster_label.text = "Roster: %d  |  Party %d/%d" % [
		GameManager.get_roster().size(), GameManager.get_party().size(), GameManager.MAX_PARTY_SIZE
	]


## Compact counts under the tokens: "Orbs B 5 · G 0 · U 0 | Potion 2 · Super 0 · Herb 0".
func _on_inventory_changed() -> void:
	_items_label.text = get_items_text()


func get_items_text() -> String:
	var gm := GameManager
	return "Orbs B %d · G %d · U %d  |  Potion %d · Super %d · Herb %d" % [
		gm.get_item_count(&"basic_orb"), gm.get_item_count(&"great_orb"), gm.get_item_count(&"ultra_orb"),
		gm.get_item_count(&"potion"), gm.get_item_count(&"super_potion"), gm.get_item_count(&"revive_herb")]
