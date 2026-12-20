class_name PartyUI
extends ModalUI
## Party management: view the roster, see a creature's stats and moves, and choose and order
## the battle party. The party is the first GameManager.MAX_PARTY_SIZE roster entries (slot 1 leads);
## everything after is storage. Click a creature to select it, click another to swap them.
## Open with P (when no other menu is open) or the shrine's "Manage Party" button. Esc closes.

const SORT_MODES: Array[String] = ["Tier", "Level", "Name"]
const ROW_HEIGHT: float = 42.0
const COLOR_ROW: Color = Color(0.17, 0.13, 0.1, 0.95)
const COLOR_ROW_HOVER: Color = Color(0.24, 0.18, 0.13, 0.95)
const COLOR_WARN: Color = Color(1.0, 0.45, 0.35)

## Roster index of the selected creature, or -1.
var _selected: int = -1
var _sort_mode: int = 0
## Roster index -> row Button for the current view (read by the smoke test).
var _rows: Dictionary = {}
var _refresh_queued: bool = false

var _party_title: Label
var _storage_title: Label
var _party_box: VBoxContainer
var _storage_box: VBoxContainer
var _sort_button: Button
var _lead_button: Button
var _detail_box: VBoxContainer
var _status_label: Label


func _ready() -> void:
	super._ready()
	add_to_group(&"party_ui")


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.1, 0.08, 0.06, 0.98), 16)
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(1100.0, 600.0)
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	root.add_child(UIKit.make_label("PARTY & STORAGE", 28, UIKit.COLOR_GOLD, true))
	root.add_child(UIKit.make_label(
		"Click a creature, then another to swap them. The active creature fights; the others step in when it faints.", 14, Color(0.8, 0.8, 0.85), true
	))

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(columns)

	var party_col := VBoxContainer.new()
	party_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_col.add_theme_constant_override("separation", 6)
	columns.add_child(party_col)
	_party_title = UIKit.make_label("", 20, Color.WHITE)
	party_col.add_child(_party_title)
	_party_box = VBoxContainer.new()
	_party_box.add_theme_constant_override("separation", 4)
	party_col.add_child(_party_box)

	var storage_col := VBoxContainer.new()
	storage_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storage_col.add_theme_constant_override("separation", 6)
	columns.add_child(storage_col)
	var storage_head := HBoxContainer.new()
	storage_col.add_child(storage_head)
	_storage_title = UIKit.make_label("", 20, Color.WHITE)
	_storage_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	storage_head.add_child(_storage_title)
	_sort_button = UIKit.make_button("", Vector2(150.0, 30.0))
	_sort_button.pressed.connect(_cycle_sort)
	storage_head.add_child(_sort_button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0.0, 260.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	storage_col.add_child(scroll)
	_storage_box = VBoxContainer.new()
	_storage_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_storage_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_storage_box)

	var detail := UIKit.make_panel(Color(0.14, 0.11, 0.09, 0.95), 10)
	detail.custom_minimum_size = Vector2(0.0, 120.0)
	root.add_child(detail)
	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 3)
	detail.add_child(_detail_box)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	root.add_child(bottom)
	_status_label = UIKit.make_label("", 15, Color(0.85, 0.85, 0.85))
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(_status_label)
	_lead_button = UIKit.make_button("Set as active", Vector2(150.0, 42.0))
	_lead_button.pressed.connect(_on_make_lead)
	bottom.add_child(_lead_button)
	var close_button := UIKit.make_button("Close", Vector2(110.0, 42.0))
	close_button.pressed.connect(close)
	bottom.add_child(close_button)

	GameManager.roster_changed.connect(_on_roster_changed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"party") and not event.is_echo():
		if is_open:
			close()
			get_viewport().set_input_as_handled()
		elif not GameManager.is_input_locked:
			open()
			get_viewport().set_input_as_handled()
		return
	super._unhandled_input(event)


func _on_opened() -> void:
	_selected = -1
	_set_status("", false)
	_queue_refresh()


func _on_roster_changed() -> void:
	if is_open:
		_queue_refresh()


## Rebuilds at the end of the frame: rows are rebuilt from inside their own pressed signal,
## and several changes in one frame cost a single rebuild.
func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


# --- Actions ----------------------------------------------------------------

func _on_row_pressed(index: int) -> void:
	if _selected == -1:
		_selected = index
		_set_status("Selected %s. Click another creature to swap, or Set as active." % _name_at(index), false)
	elif _selected == index:
		_selected = -1
		_set_status("", false)
	else:
		var first: int = _selected
		_selected = -1
		GameManager.swap_roster(first, index)
		_after_change("Swapped %s and %s." % [_name_at(first), _name_at(index)])
	_queue_refresh()


func _on_make_lead() -> void:
	if _selected < 0:
		return
	var combat := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if combat != null and combat.is_fighting():
		_set_status("Not during combat.", true)
		return
	var creature_name: String = _name_at(_selected)
	if _selected == 0:
		GameManager.set_active(null)  # slot 1 leads again
	else:
		GameManager.move_roster_to_front(_selected)
	_selected = -1
	_after_change("%s is now your active creature." % creature_name)
	_queue_refresh()


func _cycle_sort() -> void:
	_sort_mode = (_sort_mode + 1) % SORT_MODES.size()
	_queue_refresh()


## Allowed, but warn when the party has nobody able to fight while storage does.
func _after_change(message: String) -> void:
	if not GameManager.has_living_party_member() and _roster_has_conscious():
		var warning := "Warning: nobody in your party can fight! Swap in a conscious creature or heal at the shrine."
		_set_status(warning, true)
		GameManager.toast(warning)  # HUD toasts draw under menus: this one shows after closing
	else:
		_set_status(message, false)


# --- View -------------------------------------------------------------------

func _refresh() -> void:
	_refresh_queued = false
	var roster := GameManager.get_roster()
	var party_size: int = mini(GameManager.MAX_PARTY_SIZE, roster.size())
	_rows.clear()
	UIKit.clear_children(_party_box)
	UIKit.clear_children(_storage_box)

	_party_title.text = "Party  %d / %d" % [party_size, GameManager.MAX_PARTY_SIZE]
	for i: int in GameManager.MAX_PARTY_SIZE:
		if i < roster.size():
			_party_box.add_child(_make_row(i, roster[i], "%d." % (i + 1)))
		else:
			_party_box.add_child(_make_empty_slot(i))

	var storage := _sorted_storage_indices()
	_storage_title.text = "Storage  %d" % storage.size()
	_sort_button.text = "Sort: %s" % SORT_MODES[_sort_mode]
	if storage.is_empty():
		_storage_box.add_child(UIKit.make_label(
			"Storage is empty. Creatures past the first %d go here." % GameManager.MAX_PARTY_SIZE,
			14, Color(0.65, 0.65, 0.7)
		))
	for index: int in storage:
		_storage_box.add_child(_make_row(index, roster[index], ""))

	if _selected >= roster.size():
		_selected = -1
	_lead_button.disabled = _selected < 0 or roster[_selected] == GameManager.get_active() or roster[_selected].is_fainted()
	_show_detail(roster[_selected] if _selected >= 0 else null)


func _sorted_storage_indices() -> Array[int]:
	var roster := GameManager.get_roster()
	var indices: Array[int] = []
	for i: int in range(GameManager.MAX_PARTY_SIZE, roster.size()):
		indices.append(i)
	var mode: int = _sort_mode
	indices.sort_custom(func(a: int, b: int) -> bool:
		var ca: CreatureInstance = roster[a]
		var cb: CreatureInstance = roster[b]
		match mode:
			0:
				if ca.data.tier != cb.data.tier:
					return ca.data.tier > cb.data.tier
				if ca.level != cb.level:
					return ca.level > cb.level
			1:
				if ca.level != cb.level:
					return ca.level > cb.level
		return ca.get_display_name() < cb.get_display_name())
	return indices


func _make_row(index: int, inst: CreatureInstance, slot_text: String) -> Button:
	var row := Button.new()
	row.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	row.focus_mode = Control.FOCUS_NONE
	var selected: bool = index == _selected
	var normal := UIKit.make_flat_style(COLOR_ROW, 6)
	var hover := UIKit.make_flat_style(COLOR_ROW_HOVER, 6)
	for style: StyleBoxFlat in [normal, hover]:
		if selected:
			style.set_border_width_all(3)
			style.border_color = UIKit.COLOR_GOLD
	row.add_theme_stylebox_override("normal", normal)
	row.add_theme_stylebox_override("hover", hover)
	row.add_theme_stylebox_override("pressed", hover)
	if inst.is_fainted():
		row.modulate = Color(1.0, 1.0, 1.0, 0.55)
	row.pressed.connect(_on_row_pressed.bind(index))

	var line := HBoxContainer.new()
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 10.0
	line.offset_right = -10.0
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)

	if slot_text != "":
		_add_to_line(line, UIKit.make_label(slot_text, 16, UIKit.COLOR_GOLD), 24.0)
	var swatch := ColorRect.new()
	swatch.color = inst.data.placeholder_color
	swatch.custom_minimum_size = Vector2(14.0, 28.0)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_to_line(line, swatch, 0.0)
	_add_to_line(line, UIKit.make_label(CreatureDB.get_role(inst.data.role).letter, 15, UIKit.COLOR_GOLD), 14.0)
	var name_label := UIKit.make_label(inst.get_display_name(), 17, CreatureData.tier_color(inst.data.tier))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	_add_to_line(line, name_label, 0.0)
	if inst == GameManager.get_active():
		_add_to_line(line, UIKit.make_label("ACTIVE", 13, Color(0.5, 1.0, 0.55)), 0.0)
	_add_to_line(line, UIKit.make_label("Lv%d" % inst.level, 15), 44.0)
	_add_to_line(line, _make_xp_bar(inst, Vector2(50.0, 6.0)), 0.0)
	_add_to_line(line, UIKit.make_label(CreatureData.element_name(inst.data.element), 14, Color(0.8, 0.8, 0.85)), 66.0)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = float(inst.get_max_hp())
	bar.value = float(inst.current_hp)
	bar.custom_minimum_size = Vector2(80.0, 12.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UIKit.make_flat_style(Color(0.08, 0.08, 0.08), 3))
	bar.add_theme_stylebox_override("fill", UIKit.make_flat_style(_hp_color(inst.get_hp_ratio()), 3))
	_add_to_line(line, bar, 0.0)
	_add_to_line(line, UIKit.make_label("%d/%d" % [inst.current_hp, inst.get_max_hp()], 13), 58.0)
	_add_to_line(line, UIKit.make_label("+%d" % inst.duplicates if inst.duplicates > 0 else "", 13, UIKit.COLOR_GOLD), 26.0)

	_rows[index] = row
	return row


func _add_to_line(line: HBoxContainer, control: Control, min_width: float) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if control is Label:
		(control as Label).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		control.size_flags_vertical = Control.SIZE_FILL
	if min_width > 0.0:
		control.custom_minimum_size.x = min_width
	line.add_child(control)


func _make_empty_slot(slot: int) -> PanelContainer:
	var empty := PanelContainer.new()
	empty.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	empty.add_theme_stylebox_override("panel", UIKit.make_flat_style(Color(0.12, 0.1, 0.08, 0.6), 6))
	var label := UIKit.make_label("%d.  - empty slot -" % (slot + 1), 15, Color(0.5, 0.5, 0.5))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.add_child(label)
	return empty


func _show_detail(inst: CreatureInstance) -> void:
	UIKit.clear_children(_detail_box)
	if inst == null:
		_detail_box.add_child(UIKit.make_label("Select a creature to see its stats and moves.", 15, Color(0.7, 0.7, 0.75)))
		return
	var head := "%s   Lv%d   %s   %s   %s" % [
		inst.get_display_name(), inst.level,
		CreatureData.tier_name(inst.data.tier), CreatureData.element_name(inst.data.element),
		CreatureDB.get_role(inst.data.role).display_name,
	]
	if inst.duplicates > 0:
		head += "   +%d%% stats (x%d duplicates)" % [roundi(CreatureInstance.DUPLICATE_BONUS * 100.0 * inst.duplicates), inst.duplicates]
	_detail_box.add_child(UIKit.make_label(head, 18, CreatureData.tier_color(inst.data.tier)))
	var need: int = Leveling.xp_to_next(inst.level)
	var xp_row := HBoxContainer.new()
	xp_row.add_theme_constant_override("separation", 10)
	var xp_text: String = "XP %d / %d to Lv %d" % [inst.xp, need, inst.level + 1] if need > 0 else "XP MAX (Lv %d)" % Leveling.MAX_LEVEL
	xp_row.add_child(UIKit.make_label(xp_text, 14, Color(0.7, 0.8, 1.0)))
	xp_row.add_child(_make_xp_bar(inst, Vector2(220.0, 8.0)))
	_detail_box.add_child(xp_row)
	xp_row.add_child(UIKit.make_label("     HP %d / %d     ATK %d     DEF %d     SPD %d" % [
		inst.current_hp, inst.get_max_hp(), inst.get_attack(), inst.get_defense(), inst.get_speed()
	], 15))
	var grid := GridContainer.new()
	grid.name = "Abilities"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 1)
	for i: int in inst.data.kit_ids.size():
		var move := CreatureDB.get_move(StringName(inst.data.kit_ids[i]))
		if move != null:
			var locked: bool = inst.get_locked_ability(i) != null
			grid.add_child(UIKit.make_label(ability_text(move, inst, i, locked), 13, Color(0.55, 0.55, 0.55) if locked else Color(0.88, 0.88, 0.92)))
	_detail_box.add_child(grid)
	# Use item: owned heal/revive items, each disabled if it can't help this creature.
	var items := GameManager.owned_items(ItemData.Kind.HEAL) + GameManager.owned_items(ItemData.Kind.REVIVE)
	var item_row := HBoxContainer.new()
	item_row.name = "UseItemRow"
	item_row.add_theme_constant_override("separation", 8)
	item_row.add_child(UIKit.make_label("Use item:", 14, Color(0.85, 0.85, 0.9)))
	if items.is_empty():
		item_row.add_child(UIKit.make_label("no potions or herbs (buy them from the merchant)", 13, Color(0.65, 0.65, 0.7)))
	for item: ItemData in items:
		var btn := UIKit.make_button("%s x%d" % [item.display_name, GameManager.get_item_count(item.id)], Vector2(0.0, 32.0))
		btn.name = String(item.id)
		btn.add_theme_font_size_override("font_size", 13)
		btn.disabled = not GameManager.can_apply_item(item.id, inst)
		btn.pressed.connect(use_item_on.bind(item.id, inst))
		item_row.add_child(btn)
	_detail_box.add_child(item_row)


## "2. Ember: 11 Focus, instant, 6 s cooldown, 3.5 m", with the unlock level in front while locked.
static func ability_text(move: MoveData, inst: CreatureInstance, index: int, locked: bool) -> String:
	var cast: float = CombatMath.cast_time(move)
	var cooldown: float = CombatMath.cooldown(move)
	var parts: Array[String] = [
		"%d Focus" % roundi(CombatMath.focus_cost(move)),
		"instant" if cast <= 0.0 else "%s s cast" % String.num(cast, 1).trim_suffix(".0"),
		"no cooldown" if cooldown <= 0.0 else "%s s cooldown" % String.num(cooldown, 1).trim_suffix(".0"),
		"self" if move.target == MoveData.Target.SELF else "%s m" % String.num(CombatMath.ability_range(move, inst), 1).trim_suffix(".0"),
	]
	var text: String = "%d. %s: %s" % [index + 1, move.display_name, ", ".join(parts)]
	return "Lv %d  " % CreatureData.KIT_UNLOCK_LEVELS[index] + text if locked else text


## Uses a heal/revive item on `inst` outside battle. Saves. False if it had no effect.
func use_item_on(item_id: StringName, inst: CreatureInstance) -> bool:
	var line: String = GameManager.apply_item(item_id, inst)
	if line.is_empty():
		_set_status("That item won't help %s." % inst.get_display_name(), true)
		return false
	GameManager.save_game()
	_set_status(line, false)
	_show_detail(inst)
	return true


func _make_xp_bar(inst: CreatureInstance, bar_size: Vector2) -> ProgressBar:
	var need: int = Leveling.xp_to_next(inst.level)
	var bar := ProgressBar.new()
	bar.name = "XPBar"
	bar.show_percentage = false
	bar.max_value = float(maxi(need, 1))
	bar.value = float(inst.xp) if need > 0 else bar.max_value
	bar.custom_minimum_size = bar_size
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UIKit.make_flat_style(Color(0.08, 0.08, 0.08), 2))
	bar.add_theme_stylebox_override("fill", UIKit.make_flat_style(BattleUI.XP_COLOR, 2))
	return bar


func _set_status(text: String, warn: bool) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", COLOR_WARN if warn else Color(0.85, 0.85, 0.85))


func _name_at(index: int) -> String:
	var roster := GameManager.get_roster()
	return roster[index].get_display_name() if index >= 0 and index < roster.size() else "?"


func _roster_has_conscious() -> bool:
	for inst: CreatureInstance in GameManager.get_roster():
		if not inst.is_fainted():
			return true
	return false


func _hp_color(ratio: float) -> Color:
	if ratio < 0.2:
		return Color(0.9, 0.25, 0.2)
	if ratio < 0.5:
		return Color(0.95, 0.8, 0.2)
	return Color(0.3, 0.8, 0.3)
