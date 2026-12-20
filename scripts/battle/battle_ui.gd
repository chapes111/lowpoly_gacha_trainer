class_name BattleUI
extends ModalUI
## Pokemon-style battle screen driven by BattleState. Listens for GameManager.wild_battle_requested.
## Each creature panel is tinted with its placeholder_color and shows its 3D model
## (CreatureData.model_scene) through a CreatureView; without a model only the tint and name show.

const LINE_DELAY: float = 0.75
const XP_COLOR: Color = Color(0.35, 0.6, 1.0)
const XP_TWEEN_TIME: float = 0.6

var _state: BattleState
var _busy: bool = false

var _enemy_name: Label
var _enemy_bar: ProgressBar
var _enemy_art: PanelContainer
var _enemy_view: CreatureView
var _player_name: Label
var _player_bar: ProgressBar
var _player_art: PanelContainer
var _player_view: CreatureView
var _player_xp_bar: ProgressBar
var _player_xp_label: Label
## What the XP bar currently shows, so a gain can be animated (and a level-up filled to the top first).
var _xp_shown_for: CreatureInstance = null
var _xp_shown_level: int = 0
var _log_label: Label
var _hint_label: Label
var _menu_box: VBoxContainer
## Game events already sent this battle (level-ups by index, fainted party members).
var _level_ups_reported: int = 0
var _fainted_reported: Array[CreatureInstance] = []


func _build_ui() -> void:
	menu_sounds = false  # battles get their own sounds later; no menu open/close clicks
	GameManager.wild_battle_requested.connect(start_battle)

	var dim := UIKit.make_dim_overlay(Color(0.05, 0.12, 0.05, 0.92))
	add_child(dim)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 40)
	dim.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	# Arena: player on the left, wild on the right.
	var arena := UIKit.make_panel(Color(0.18, 0.28, 0.16, 0.95))
	arena.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(arena)
	var arena_row := HBoxContainer.new()
	arena_row.add_theme_constant_override("separation", 40)
	arena.add_child(arena_row)

	var player_col := VBoxContainer.new()
	player_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arena_row.add_child(player_col)
	_player_name = UIKit.make_label("", 22)
	player_col.add_child(_player_name)
	_player_bar = _make_hp_bar()
	player_col.add_child(_player_bar)
	var xp_row := HBoxContainer.new()
	xp_row.add_theme_constant_override("separation", 8)
	player_col.add_child(xp_row)
	_player_xp_bar = ProgressBar.new()
	_player_xp_bar.show_percentage = false
	_player_xp_bar.custom_minimum_size = Vector2(0.0, 8.0)
	_player_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_player_xp_bar.add_theme_stylebox_override("background", UIKit.make_flat_style(Color(0.1, 0.1, 0.1), 3))
	_player_xp_bar.add_theme_stylebox_override("fill", UIKit.make_flat_style(XP_COLOR, 3))
	xp_row.add_child(_player_xp_bar)
	_player_xp_label = UIKit.make_label("", 12, Color(0.7, 0.8, 1.0))
	xp_row.add_child(_player_xp_label)
	_player_art = _make_creature_panel()
	_player_view = _player_art.get_child(0) as CreatureView
	_player_view.faces_right = true
	player_col.add_child(_player_art)

	var enemy_col := VBoxContainer.new()
	enemy_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arena_row.add_child(enemy_col)
	_enemy_name = UIKit.make_label("", 22)
	enemy_col.add_child(_enemy_name)
	_enemy_bar = _make_hp_bar()
	enemy_col.add_child(_enemy_bar)
	_enemy_art = _make_creature_panel()
	_enemy_view = _enemy_art.get_child(0) as CreatureView
	_enemy_view.faces_right = false
	enemy_col.add_child(_enemy_art)

	# Log + menu
	var bottom := UIKit.make_panel()
	root.add_child(bottom)
	var bottom_col := VBoxContainer.new()
	bottom_col.add_theme_constant_override("separation", 8)
	bottom.add_child(bottom_col)
	_log_label = UIKit.make_label("", 20)
	_log_label.custom_minimum_size = Vector2(0.0, 56.0)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom_col.add_child(_log_label)
	_hint_label = UIKit.make_label("", 14, Color(0.75, 0.75, 0.8))
	bottom_col.add_child(_hint_label)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 6)
	_menu_box.custom_minimum_size = Vector2(0.0, 100.0)
	bottom_col.add_child(_menu_box)


## Entry point: called through the GameManager.wild_battle_requested signal.
func start_battle(wild: CreatureInstance) -> void:
	if is_open:
		return
	_state = BattleState.new(GameManager.get_party(), wild)
	_xp_shown_for = null  # first refresh sets the XP bar directly
	if _state.active == null:
		GameManager.toast("Your team is exhausted! Rest at the shrine.")
		return
	can_close = false
	open()
	_refresh_panels()
	_clear_menu()
	_busy = true
	var intro: Array[String] = [
		"A wild %s (Lv%d) appeared!" % [wild.data.display_name, wild.level],
		"Go, %s!" % _state.active.get_display_name(),
	]
	_level_ups_reported = 0
	_fainted_reported.clear()
	for inst: CreatureInstance in _state.party:
		if inst.is_fainted():
			_fainted_reported.append(inst)
	GameManager.emit_event(&"battle_started", {"wild_level": wild.level})
	await _play_log(intro)
	_busy = false
	_show_main_menu()


# --- Menus ------------------------------------------------------------------

func _show_main_menu() -> void:
	_clear_menu()
	_hint_label.text = _catch_hint()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	var fight := UIKit.make_button("Fight", Vector2(140.0, 46.0))
	fight.pressed.connect(_show_moves_menu)
	row.add_child(fight)
	var orb := UIKit.make_button("Orb (%d)" % _total_owned(ItemData.Kind.ORB), Vector2(130.0, 46.0))
	orb.name = "OrbButton"
	orb.disabled = _total_owned(ItemData.Kind.ORB) == 0
	orb.pressed.connect(_show_orb_menu)
	row.add_child(orb)
	var item_count: int = _total_owned(ItemData.Kind.HEAL) + _total_owned(ItemData.Kind.REVIVE)
	var item := UIKit.make_button("Item (%d)" % item_count, Vector2(130.0, 46.0))
	item.name = "ItemButton"
	item.disabled = item_count == 0
	item.pressed.connect(_show_item_menu)
	row.add_child(item)
	var team := UIKit.make_button("Team", Vector2(130.0, 46.0))
	team.pressed.connect(_show_team_menu.bind(false))
	row.add_child(team)
	var run := UIKit.make_button("Run", Vector2(130.0, 46.0))
	run.pressed.connect(func() -> void: _do_action(_state.player_flee()))
	row.add_child(run)


## "Catch chance with Basic Orb: ~41%" for the cheapest owned orb, or a shop hint with none.
func _catch_hint() -> String:
	var owned := GameManager.owned_items(ItemData.Kind.ORB)
	if owned.is_empty():
		return "No orbs! Buy orbs from the merchant in town."
	var orb: ItemData = owned[0]
	return "Catch chance with %s: ~%d%%  (weaken it first!)" % [orb.display_name, roundi(_state.catch_chance(orb.power) * 100.0)]


func _total_owned(kind: ItemData.Kind) -> int:
	var total: int = 0
	for item: ItemData in GameManager.owned_items(kind):
		total += GameManager.get_item_count(item.id)
	return total


## One button per orb type: count and current catch chance; disabled when none are owned.
func _show_orb_menu() -> void:
	_clear_menu()
	var parts: Array[String] = []
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	for orb: ItemData in CreatureDB.get_items():
		if orb.kind != ItemData.Kind.ORB:
			continue
		var count: int = GameManager.get_item_count(orb.id)
		var pct: int = roundi(_state.catch_chance(orb.power) * 100.0)
		parts.append("%s ~%d%%" % [orb.display_name, pct])
		var btn := UIKit.make_button("%s x%d\n~%d%% catch" % [orb.display_name, count, pct], Vector2(170.0, 56.0))
		btn.name = String(orb.id)
		btn.disabled = count == 0
		btn.pressed.connect(func() -> void: _do_action(_state.player_throw_orb(orb.id)))
		row.add_child(btn)
	_hint_label.text = "Catch chance: " + "  |  ".join(parts)
	var back := UIKit.make_button("Back", Vector2(100.0, 56.0))
	back.pressed.connect(_show_main_menu)
	row.add_child(back)


## Owned heal/revive items; disabled if no party member can use it.
func _show_item_menu() -> void:
	_clear_menu()
	_hint_label.text = "Using an item costs your turn."
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	for item: ItemData in GameManager.owned_items(ItemData.Kind.HEAL) + GameManager.owned_items(ItemData.Kind.REVIVE):
		var btn := UIKit.make_button("%s x%d" % [item.display_name, GameManager.get_item_count(item.id)], Vector2(170.0, 56.0))
		btn.name = String(item.id)
		btn.disabled = not _state.party.any(func(inst: CreatureInstance) -> bool: return GameManager.can_apply_item(item.id, inst))
		btn.pressed.connect(_show_item_target_menu.bind(item.id))
		row.add_child(btn)
	var back := UIKit.make_button("Back", Vector2(100.0, 56.0))
	back.pressed.connect(_show_main_menu)
	row.add_child(back)


func _show_item_target_menu(item_id: StringName) -> void:
	_clear_menu()
	_hint_label.text = "Use %s on which creature?" % CreatureDB.get_item(item_id).display_name
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	for i: int in _state.party.size():
		var inst: CreatureInstance = _state.party[i]
		var btn := UIKit.make_button(
			"%s Lv%d\nHP %d/%d" % [inst.get_display_name(), inst.level, inst.current_hp, inst.get_max_hp()],
			Vector2(150.0, 56.0))
		btn.disabled = not GameManager.can_apply_item(item_id, inst)
		btn.pressed.connect(func() -> void: _do_action(_state.player_use_item(item_id, i)))
		row.add_child(btn)
	var back := UIKit.make_button("Back", Vector2(100.0, 56.0))
	back.pressed.connect(_show_item_menu)
	row.add_child(back)


func _show_moves_menu() -> void:
	_clear_menu()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	var moves := _state.get_active_moves()
	for i: int in moves.size():
		var move: MoveData = moves[i]
		var btn := UIKit.make_button(
			"%s\n%s  Pow %d" % [move.display_name, CreatureData.element_name(move.element), move.power],
			Vector2(170.0, 56.0)
		)
		btn.pressed.connect(_on_move_pressed.bind(i))
		row.add_child(btn)
	var back := UIKit.make_button("Back", Vector2(100.0, 56.0))
	back.pressed.connect(_show_main_menu)
	row.add_child(back)


func _show_team_menu(forced: bool) -> void:
	_clear_menu()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_menu_box.add_child(row)
	for i: int in _state.party.size():
		var inst: CreatureInstance = _state.party[i]
		var btn := UIKit.make_button(
			"%s Lv%d\nHP %d/%d" % [inst.get_display_name(), inst.level, inst.current_hp, inst.get_max_hp()],
			Vector2(150.0, 56.0)
		)
		btn.disabled = inst.is_fainted() or inst == _state.active
		btn.pressed.connect(_on_switch_pressed.bind(i))
		row.add_child(btn)
	if not forced:
		var back := UIKit.make_button("Back", Vector2(100.0, 56.0))
		back.pressed.connect(_show_main_menu)
		row.add_child(back)


func _show_end_menu() -> void:
	_clear_menu()
	_hint_label.text = ""
	var cont := UIKit.make_button("Continue", Vector2(200.0, 50.0))
	cont.pressed.connect(_finish)
	_menu_box.add_child(cont)


# --- Actions ----------------------------------------------------------------

func _on_move_pressed(index: int) -> void:
	_do_action(_state.player_use_move(index))


func _on_switch_pressed(index: int) -> void:
	_do_action(_state.player_switch(index))


func _do_action(lines: Array[String]) -> void:
	if _busy:
		return
	_busy = true
	_clear_menu()
	await _play_log(lines)
	_refresh_panels()
	_busy = false
	_emit_battle_events()
	match _state.phase:
		BattleState.Phase.PLAYER_INPUT:
			_show_main_menu()
		BattleState.Phase.FORCED_SWITCH:
			_show_team_menu(true)
		_:
			_show_end_menu()


## Game events for what the last action changed (sent after its log lines have played).
func _emit_battle_events() -> void:
	for inst: CreatureInstance in _state.party:
		if inst.is_fainted() and not _fainted_reported.has(inst):
			_fainted_reported.append(inst)
			GameManager.emit_event(&"creature_fainted", {"name": inst.get_display_name()})
	while _level_ups_reported < _state.level_ups.size():
		GameManager.emit_event(&"level_up", _state.level_ups[_level_ups_reported])
		_level_ups_reported += 1
	match _state.phase:
		BattleState.Phase.WON:
			GameManager.emit_event(&"battle_won", _wild_event())
		BattleState.Phase.CAUGHT:
			GameManager.emit_event(&"creature_caught", _wild_event())


## The same keys as a world fight; a turn-based battle is in no area, so it counts for no quest.
func _wild_event() -> Dictionary:
	var wild: CreatureInstance = _state.wild
	return {"world": false, "species_id": wild.data.id, "species": wild.data.id, "level": wild.level, "area_id": &"", "camp_id": &""}


func _finish() -> void:
	if _state.phase == BattleState.Phase.LOST:
		GameManager.whiteout()
	GameManager.save_game()
	can_close = true
	close()


func _play_log(lines: Array[String]) -> void:
	for line: String in lines:
		_log_label.text = line
		await get_tree().create_timer(LINE_DELAY).timeout
	_refresh_panels()


# --- View -------------------------------------------------------------------

func _refresh_panels() -> void:
	if _state == null:
		return
	_apply_creature(_player_name, _player_bar, _player_art, _state.active)
	_apply_creature(_enemy_name, _enemy_bar, _enemy_art, _state.wild)
	_player_view.show_creature(_state.active)
	_enemy_view.show_creature(_state.wild)
	_update_xp_bar(_state.active)


## Same creature and level: tween to the new XP. Levelled up: fill to the top, then restart from 0
## at the new level's size. Different creature: jump straight to its values.
func _update_xp_bar(inst: CreatureInstance) -> void:
	var need: int = Leveling.xp_to_next(inst.level)
	_player_xp_label.text = "XP %d/%d" % [inst.xp, need] if need > 0 else "XP MAX"
	var target_max: float = float(maxi(need, 1))
	var target_value: float = float(inst.xp) if need > 0 else target_max
	if inst != _xp_shown_for:
		_player_xp_bar.max_value = target_max
		_player_xp_bar.value = target_value
	elif inst.level != _xp_shown_level:
		var tween := create_tween()
		tween.tween_property(_player_xp_bar, "value", _player_xp_bar.max_value, XP_TWEEN_TIME * 0.5)
		tween.tween_callback(func() -> void:
			_player_xp_bar.max_value = target_max
			_player_xp_bar.value = 0.0)
		tween.tween_property(_player_xp_bar, "value", target_value, XP_TWEEN_TIME)
	elif not is_equal_approx(_player_xp_bar.value, target_value):
		create_tween().tween_property(_player_xp_bar, "value", target_value, XP_TWEEN_TIME)
	_xp_shown_for = inst
	_xp_shown_level = inst.level


func _apply_creature(name_label: Label, bar: ProgressBar, art: PanelContainer, inst: CreatureInstance) -> void:
	name_label.text = "%s  Lv%d  [%s]" % [
		inst.get_display_name(), inst.level, CreatureData.element_name(inst.data.element)
	]
	name_label.add_theme_color_override("font_color", CreatureData.tier_color(inst.data.tier))
	bar.max_value = float(inst.get_max_hp())
	create_tween().tween_property(bar, "value", float(inst.current_hp), 0.35)
	var ratio: float = inst.get_hp_ratio()
	var fill_color := Color(0.3, 0.8, 0.3)
	if ratio < 0.2:
		fill_color = Color(0.9, 0.25, 0.2)
	elif ratio < 0.5:
		fill_color = Color(0.95, 0.8, 0.2)
	bar.add_theme_stylebox_override("fill", UIKit.make_flat_style(fill_color, 4))
	var style := art.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		# Full colour when there is no model; a soft tint behind a model.
		var bg: Color = inst.data.placeholder_color
		style.bg_color = bg if inst.data.model_scene == null else bg.lerp(Color(0.12, 0.16, 0.1), 0.6)
	var label := art.get_child(1) as Label
	label.text = inst.data.display_name.to_upper()
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if inst.data.model_scene == null else VERTICAL_ALIGNMENT_BOTTOM


func _make_hp_bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 18.0)
	bar.add_theme_stylebox_override("background", UIKit.make_flat_style(Color(0.1, 0.1, 0.1), 4))
	return bar


func _make_creature_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0.0, 220.0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Each panel needs its own StyleBox: _apply_creature recolours it per creature.
	panel.add_theme_stylebox_override("panel", UIKit.make_flat_style(Color.WHITE, 12))
	panel.add_child(CreatureView.new())
	var label := UIKit.make_label("", 26, Color.WHITE, true)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	panel.add_child(label)
	return panel


func _clear_menu() -> void:
	UIKit.clear_children(_menu_box)
