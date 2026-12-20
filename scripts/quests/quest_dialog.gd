class_name QuestDialog
extends ModalUI
## Talking to a QuestGiver: its quests on offer, in progress and ready to turn in. A list when it has several;
## Accept / Decline for an offer, Complete for a finished quest, Close otherwise. Esc closes. One per world, made by
## QuestManager (group "quest_dialog").

var npc: NpcData
var selected: QuestData
var _quests: QuestManager
var _title: Label
var _list: VBoxContainer
var _body: VBoxContainer
var _quest_title: Label
var _text: Label
var _objectives: Label
var _rewards: Label
var _status: Label
var accept_button: Button
var decline_button: Button
var complete_button: Button
var close_button: Button


func _ready() -> void:
	super._ready()
	add_to_group(&"quest_dialog")
	_quests = get_parent() as QuestManager


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay(Color(0.0, 0.0, 0.0, 0.35))
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.16, 0.11, 0.07, 0.97))
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(620.0, 0.0)
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)
	_title = UIKit.make_label("", 26, UIKit.COLOR_GOLD, true)
	root.add_child(_title)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	root.add_child(_list)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	root.add_child(_body)
	_quest_title = UIKit.make_label("", 22, Color(1.0, 0.92, 0.7))
	_body.add_child(_quest_title)
	_text = UIKit.make_label("", 16, Color(0.93, 0.9, 0.84))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(600.0, 0.0)
	_body.add_child(_text)
	_objectives = UIKit.make_label("", 15, Color(0.85, 0.85, 0.8))
	_body.add_child(_objectives)
	_rewards = UIKit.make_label("", 15, UIKit.COLOR_GOLD)
	_body.add_child(_rewards)
	_status = UIKit.make_label("", 15, Color(0.6, 0.95, 0.6), true)
	root.add_child(_status)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	root.add_child(row)
	accept_button = UIKit.make_button("Accept", Vector2(150.0, 42.0))
	accept_button.pressed.connect(accept)
	row.add_child(accept_button)
	complete_button = UIKit.make_button("Complete", Vector2(150.0, 42.0))
	complete_button.pressed.connect(complete)
	row.add_child(complete_button)
	decline_button = UIKit.make_button("Decline", Vector2(150.0, 42.0))
	decline_button.pressed.connect(close)
	row.add_child(decline_button)
	close_button = UIKit.make_button("Close (Esc)", Vector2(150.0, 42.0))
	close_button.pressed.connect(close)
	row.add_child(close_button)


## Opens on `who`'s quests: the first ready to turn in, else the first on offer, else the first in progress.
func open_for(who: NpcData) -> void:
	npc = who
	_status.text = ""
	var quests := _quests.quests_at(who.npc_id)
	selected = null
	for want: QuestRules.State in [QuestRules.State.COMPLETE, QuestRules.State.AVAILABLE, QuestRules.State.ACTIVE]:
		for quest: QuestData in quests:
			if selected == null and _quests.state(quest.id) == want:
				selected = quest
	open()
	_refresh()


func select(quest: QuestData) -> void:
	selected = quest
	_status.text = ""
	_refresh()


func _refresh() -> void:
	if npc == null:
		return
	_title.text = npc.display_name
	var quests := _quests.quests_at(npc.npc_id)
	UIKit.clear_children(_list)
	if quests.size() > 1:
		for quest: QuestData in quests:
			var state := _quests.state(quest.id)
			var mark: String = "?" if state == QuestRules.State.COMPLETE or state == QuestRules.State.ACTIVE else "!"
			var btn := UIKit.make_button("%s  %s" % [mark, quest.title], Vector2(600.0, 34.0))
			btn.name = String(quest.id)
			btn.toggle_mode = true
			btn.button_pressed = quest == selected
			btn.add_theme_color_override("font_color", QuestGiver.COLOR_GREY if state == QuestRules.State.ACTIVE else QuestGiver.COLOR_YELLOW)
			btn.pressed.connect(select.bind(quest))
			_list.add_child(btn)
	_list.visible = quests.size() > 1
	var state := _quests.state(selected.id) if selected != null else QuestRules.State.LOCKED
	_body.visible = selected != null
	if selected == null:
		_text.text = _idle_text()
	else:
		_quest_title.text = "%s  (Lv %d)" % [selected.title, selected.recommended_level]
		var diff: int = selected.recommended_level - QuestManager.player_level()
		_quest_title.add_theme_color_override("font_color", CombatMath.level_color(diff))
		match state:
			QuestRules.State.AVAILABLE:
				_text.text = selected.offer_text
			QuestRules.State.COMPLETE:
				_text.text = selected.complete_text
			_:
				_text.text = selected.progress_text
		_objectives.text = objectives_text(selected)
		_rewards.text = "Rewards: %s" % ", ".join(reward_parts(selected))
	if selected == null:
		_body.visible = true
		_quest_title.text = ""
		_objectives.text = ""
		_rewards.text = ""
	accept_button.visible = state == QuestRules.State.AVAILABLE
	decline_button.visible = state == QuestRules.State.AVAILABLE
	complete_button.visible = state == QuestRules.State.COMPLETE
	close_button.visible = not (accept_button.visible or complete_button.visible)


## What a giver says with nothing to hand out: a hint when a quest needs a higher level.
func _idle_text() -> String:
	for quest: QuestData in _quests.all_quests():
		if quest.giver_npc_id == npc.npc_id and _quests.state(quest.id) == QuestRules.State.TOO_LOW:
			return "I may have work for you once your partner reaches Lv %d." % quest.level_min
	return "Safe travels, trainer."


func objectives_text(quest: QuestData) -> String:
	var progress := _quests.progress(quest.id)
	var lines: Array[String] = []
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		lines.append("•  %s: %d/%d" % [QuestManager.objective_text(obj), progress[i], obj.count])
	return "\n".join(lines)


static func reward_parts(quest: QuestData) -> Array[String]:
	var parts: Array[String] = []
	if quest.reward_xp > 0:
		parts.append("%d XP" % quest.reward_xp)
	if quest.reward_tokens > 0:
		parts.append("%d tokens" % quest.reward_tokens)
	for item_id: String in quest.reward_items:
		var item := CreatureDB.get_item(StringName(item_id))
		parts.append("%d %s" % [int(quest.reward_items[item_id]), item.display_name if item != null else item_id])
	return parts


func accept() -> void:
	if selected != null and _quests.accept(selected.id):
		_next_or_close()


func complete() -> void:
	if selected == null:
		return
	var lines := _quests.turn_in(selected.id)
	if lines.is_empty():
		return
	AudioManager.play_sfx(&"goal_complete", -6.0)
	_next_or_close(" · ".join(lines))


## Stays open on the next quest this NPC has (a follow-up, or another on offer), else closes.
func _next_or_close(status: String = "") -> void:
	var quests := _quests.quests_at(npc.npc_id).filter(func(q: QuestData) -> bool: return _quests.state(q.id) != QuestRules.State.ACTIVE)
	if quests.is_empty():
		close()
		return
	selected = quests[0]
	_refresh()
	_status.text = status
