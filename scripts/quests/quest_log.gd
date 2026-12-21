class_name QuestLog
extends ModalUI
## The quest log (L): quests taken, grouped by area on the left; the chosen one's text, objectives, rewards and
## recommended level (coloured like mob levels) on the right, with Track, Focus and Abandon (asks first).

var selected: QuestData
var _quests: QuestManager
var _list: VBoxContainer
var _title: Label
var _level: Label
var _text: Label
var _objectives: Label
var _rewards: Label
var _empty: Label
var track_button: Button
var focus_button: Button
var abandon_button: Button
var confirm_box: HBoxContainer
var confirm_yes: Button


func _ready() -> void:
	super._ready()
	add_to_group(&"quest_log")
	_quests = get_parent() as QuestManager
	_quests.quest_changed.connect(func(_id: StringName) -> void:
		if is_open:
			_refresh())


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay(Color(0.0, 0.0, 0.0, 0.45))
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.15, 0.1, 0.07, 0.97))
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)
	root.add_child(UIKit.make_label("QUEST LOG", 28, UIKit.COLOR_GOLD, true))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	root.add_child(cols)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300.0, 420.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cols.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(460.0, 420.0)
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	_title = UIKit.make_label("", 22, Color(1.0, 0.92, 0.7))
	right.add_child(_title)
	_level = UIKit.make_label("", 15)
	right.add_child(_level)
	_text = UIKit.make_label("", 15, Color(0.92, 0.9, 0.84))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(450.0, 0.0)
	right.add_child(_text)
	_objectives = UIKit.make_label("", 15, Color(0.88, 0.88, 0.82))
	right.add_child(_objectives)
	_rewards = UIKit.make_label("", 15, UIKit.COLOR_GOLD)
	_rewards.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rewards.custom_minimum_size = Vector2(450.0, 0.0)
	right.add_child(_rewards)
	_empty = UIKit.make_label("No quests yet. Look for a yellow ! over someone's head.", 16, Color(0.8, 0.8, 0.8))
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.custom_minimum_size = Vector2(450.0, 0.0)
	right.add_child(_empty)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	right.add_child(row)
	track_button = UIKit.make_button("Track", Vector2(120.0, 40.0))
	track_button.pressed.connect(toggle_track)
	row.add_child(track_button)
	focus_button = UIKit.make_button("Show the way", Vector2(150.0, 40.0))
	focus_button.pressed.connect(focus)
	row.add_child(focus_button)
	abandon_button = UIKit.make_button("Abandon", Vector2(120.0, 40.0))
	abandon_button.pressed.connect(ask_abandon)
	row.add_child(abandon_button)
	confirm_box = HBoxContainer.new()
	confirm_box.add_theme_constant_override("separation", 10)
	right.add_child(confirm_box)
	confirm_box.add_child(UIKit.make_label("Abandon this quest? Its progress and quest items are lost.", 14, Color(1.0, 0.6, 0.5)))
	confirm_yes = UIKit.make_button("Abandon", Vector2(100.0, 34.0))
	confirm_yes.pressed.connect(abandon)
	confirm_box.add_child(confirm_yes)
	var no := UIKit.make_button("Keep", Vector2(80.0, 34.0))
	no.pressed.connect(func() -> void: confirm_box.visible = false)
	confirm_box.add_child(no)
	var close_button := UIKit.make_button("Close (L / Esc)", Vector2(180.0, 42.0))
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(close)
	root.add_child(close_button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"quest_log") and not event.is_echo():
		if is_open:
			close()
			get_viewport().set_input_as_handled()
		elif not GameManager.is_input_locked:
			open()
			get_viewport().set_input_as_handled()
		return
	super._unhandled_input(event)


func _on_opened() -> void:
	var active := _quests.active_quests()
	if selected == null or not active.has(selected):
		selected = _quests.focused() if _quests.focused() != null else (active[0] if not active.is_empty() else null)
	_refresh()


func select(quest: QuestData) -> void:
	selected = quest
	_refresh()


## Area display name for grouping ("Journeys" for errands between hubs).
static func group_name(quest: QuestData) -> String:
	var area := CreatureDB.get_area(quest.area_id)
	return area.display_name if area != null else "Journeys"


func _refresh() -> void:
	confirm_box.visible = false
	UIKit.clear_children(_list)
	var active := _quests.active_quests()
	if selected != null and not active.has(selected):
		selected = active[0] if not active.is_empty() else null
	var groups: Dictionary = {}
	for quest: QuestData in active:
		var g := group_name(quest)
		if not groups.has(g):
			groups[g] = []
		(groups[g] as Array).append(quest)
	var names: Array = groups.keys()
	names.sort()
	for g: String in names:
		_list.add_child(UIKit.make_label(g, 16, UIKit.COLOR_GOLD))
		for quest: QuestData in groups[g]:
			var done: bool = _quests.state(quest.id) == QuestRules.State.COMPLETE
			var btn := UIKit.make_button("  %s%s" % [quest.title, "  (done)" if done else ""], Vector2(290.0, 32.0))
			btn.name = String(quest.id)
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.toggle_mode = true
			btn.button_pressed = quest == selected
			btn.add_theme_color_override("font_color", CombatMath.level_color(quest.recommended_level - QuestManager.player_level()))
			btn.pressed.connect(select.bind(quest))
			_list.add_child(btn)
	var has := selected != null
	for node: Control in [_title, _level, _text, _objectives, _rewards, track_button, focus_button, abandon_button]:
		node.visible = has
	_empty.visible = not has
	if not has:
		return
	_title.text = selected.title
	_level.text = "Recommended Lv %d" % selected.recommended_level
	_level.add_theme_color_override("font_color", CombatMath.level_color(selected.recommended_level - QuestManager.player_level()))
	var done: bool = _quests.state(selected.id) == QuestRules.State.COMPLETE
	_text.text = selected.offer_text
	var lines: Array[String] = []
	var progress := _quests.progress(selected.id)
	for i: int in selected.objectives.size():
		lines.append("•  %s: %d/%d" % [QuestManager.objective_text(selected.objectives[i]), progress[i], selected.objectives[i].count])
	if done:
		lines.append("Return to %s." % QuestManager.npc_name(selected.turn_in_npc_id))
	_objectives.text = "\n".join(lines)
	_rewards.text = "Rewards: %s" % ", ".join(QuestDialog.reward_parts(selected))
	track_button.text = "Untrack" if _quests.is_tracked(selected.id) else "Track"
	track_button.disabled = not _quests.is_tracked(selected.id) and _quests.tracked_quests().size() >= QuestManager.MAX_TRACKED
	focus_button.disabled = _quests.focused() == selected


func toggle_track() -> void:
	if selected != null:
		_quests.set_tracked(selected.id, not _quests.is_tracked(selected.id))


func focus() -> void:
	if selected != null:
		_quests.set_focus(selected.id)


func ask_abandon() -> void:
	confirm_box.visible = selected != null


func abandon() -> void:
	if selected != null and confirm_box.visible:
		_quests.abandon(selected.id)
