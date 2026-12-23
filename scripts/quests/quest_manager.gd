class_name QuestManager
extends Node
## Applies QuestRules to the save: accepting and abandoning quests, progress from game events, tracking and focus.
## Gameplay code only emits events (GameManager.emit_event); this node listens. One per world (group "quest_manager").

## Any quest's state or progress changed (also accept, abandon, turn-in). `id` "" = several at once (load, level-up).
signal quest_changed(id: StringName)

## Quests shown in the HUD tracker at once.
const MAX_TRACKED: int = 5

## Every quest by id. Loaded from CreatureDB; tests may add their own with register().
var catalog: Dictionary = {}


func _ready() -> void:
	add_to_group(&"quest_manager")
	var dialog := QuestDialog.new()
	dialog.name = "QuestDialog"
	add_child(dialog)
	var log_ui := QuestLog.new()
	log_ui.name = "QuestLog"
	add_child(log_ui)
	var tracker := QuestTracker.new()
	tracker.name = "QuestTracker"
	add_child(tracker)
	for quest: QuestData in CreatureDB.get_quests():
		catalog[quest.id] = quest
	GameManager.game_event.connect(_on_game_event)
	GameManager.inventory_changed.connect(_on_inventory_changed)
	GameManager.roster_changed.connect(func() -> void: quest_changed.emit(&""))


func register(quest: QuestData) -> void:
	catalog[quest.id] = quest
	quest_changed.emit(quest.id)


func get_quest(id: StringName) -> QuestData:
	return catalog.get(id) as QuestData


func all_quests() -> Array[QuestData]:
	var out: Array[QuestData] = []
	for quest: QuestData in catalog.values():
		out.append(quest)
	return out


## The active creature's level (0 with nobody able to fight).
static func player_level() -> int:
	var active := GameManager.get_active()
	return active.level if active != null else 0


func state(id: StringName) -> QuestRules.State:
	var quest := get_quest(id)
	return QuestRules.state_of(quest, GameManager.save_data, player_level()) if quest != null else QuestRules.State.LOCKED


func progress(id: StringName) -> Array[int]:
	var quest := get_quest(id)
	return QuestRules.progress_of(quest, GameManager.save_data) if quest != null else ([] as Array[int])


## Quests taken and not turned in, in catalog order.
func active_quests() -> Array[QuestData]:
	var out: Array[QuestData] = []
	for quest: QuestData in all_quests():
		if GameManager.save_data.quests.has(String(quest.id)):
			out.append(quest)
	return out


func marker_for(npc_id: StringName) -> QuestRules.Marker:
	return QuestRules.marker_for(npc_id, all_quests(), GameManager.save_data, player_level())


func quests_at(npc_id: StringName) -> Array[QuestData]:
	return QuestRules.quests_at(npc_id, all_quests(), GameManager.save_data, player_level())


## Takes the quest when it is on offer. Tracks it while fewer than MAX_TRACKED are tracked, and focuses it when nothing is.
func accept(id: StringName) -> bool:
	var quest := get_quest(id)
	if quest == null or state(id) != QuestRules.State.AVAILABLE:
		return false
	var p: Array[int] = []
	p.resize(quest.objectives.size())
	p.fill(0)
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	var here := CreatureDB.area_at(player.global_position) if player != null else null
	p = QuestRules.visited_now(quest, p, here.id if here != null else &"")
	p = QuestRules.collected(quest, p, GameManager.get_item_count)
	GameManager.save_data.quests[String(id)] = {"progress": p, "tracked": tracked_quests().size() < MAX_TRACKED}
	if GameManager.save_data.focused_quest == "":
		GameManager.save_data.focused_quest = String(id)
	GameManager.save_game()
	GameManager.toast("Quest accepted: %s" % quest.title)
	GameManager.emit_event(&"quest_accepted", {"quest_id": id})
	quest_changed.emit(id)
	return true


## Gives the quest up: progress and its quest items go, and it can be taken again.
func abandon(id: StringName) -> bool:
	var quest := get_quest(id)
	if quest == null or not GameManager.save_data.quests.has(String(id)):
		return false
	_drop(id)
	_remove_quest_items(quest)
	GameManager.save_game()
	GameManager.toast("Quest abandoned: %s" % quest.title)
	quest_changed.emit(id)
	return true


## Turns in a finished quest at its turn-in NPC: quest items go, then XP to the active creature, tokens and items.
## Paid once: the quest moves to completed_quests in the same step. Returns "<title> complete" and the reward lines
## ([] if it wasn't ready to turn in).
func turn_in(id: StringName) -> Array[String]:
	var lines: Array[String] = []
	var quest := get_quest(id)
	if quest == null or state(id) != QuestRules.State.COMPLETE:
		return lines
	lines.append("%s complete" % quest.title)
	_remove_quest_items(quest)
	_drop(id)
	GameManager.save_data.completed_quests.append(String(id))
	var active := GameManager.get_active()
	if active != null and quest.reward_xp > 0 and active.level < Leveling.MAX_LEVEL:
		var old_level: int = active.level
		active.add_xp(quest.reward_xp)
		lines.append("%s gained %d XP" % [active.get_display_name(), quest.reward_xp])
		if active.level > old_level:
			lines.append("%s grew to Lv %d!" % [active.get_display_name(), active.level])
			GameManager.emit_event(&"level_up", {"name": active.get_display_name(), "old_level": old_level, "new_level": active.level})
			var combat := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
			if combat != null:
				combat.refresh_after_level_up()
	if quest.reward_tokens > 0:
		GameManager.add_tokens(quest.reward_tokens)
		lines.append("+%d tokens" % quest.reward_tokens)
	for item_id: String in quest.reward_items:
		var item := CreatureDB.get_item(StringName(item_id))
		if item != null:
			GameManager.add_item(item.id, int(quest.reward_items[item_id]))
			lines.append("+%d %s" % [int(quest.reward_items[item_id]), item.display_name])
	GameManager.roster_changed.emit()
	GameManager.save_game()
	GameManager.toast(" · ".join(lines))
	GameManager.emit_event(&"quest_turned_in", {"quest_id": id})
	quest_changed.emit(id)
	return lines


## Quest items a world kill drops (battle_won `data`); they are added to the inventory here. WorldCombat shows them.
func roll_drops(data: Dictionary) -> Array[ItemData]:
	var out: Array[ItemData] = []
	for quest: QuestData in active_quests():
		for item_id: StringName in QuestRules.drops(quest, progress(quest.id), data):
			var item := CreatureDB.get_item(item_id)
			if item != null:
				GameManager.add_item(item_id)
				out.append(item)
	return out


func _drop(id: StringName) -> void:
	GameManager.save_data.quests.erase(String(id))
	if GameManager.save_data.focused_quest == String(id):
		var left := active_quests()
		GameManager.save_data.focused_quest = String(left[0].id) if not left.is_empty() else ""


func _remove_quest_items(quest: QuestData) -> void:
	for obj: ObjectiveData in quest.objectives:
		if obj.type == ObjectiveData.Type.COLLECT:
			GameManager.remove_item(obj.item_id, GameManager.get_item_count(obj.item_id))


# --- Tracking and focus ---------------------------------------------------------

func is_tracked(id: StringName) -> bool:
	return bool((GameManager.save_data.quests.get(String(id), {}) as Dictionary).get("tracked", false))


func tracked_quests() -> Array[QuestData]:
	return active_quests().filter(func(q: QuestData) -> bool: return is_tracked(q.id))


## False when tracking one more would pass MAX_TRACKED.
func set_tracked(id: StringName, on: bool) -> bool:
	var entry: Dictionary = GameManager.save_data.quests.get(String(id), {})
	if entry.is_empty() or (on and not is_tracked(id) and tracked_quests().size() >= MAX_TRACKED):
		return false
	entry["tracked"] = on
	quest_changed.emit(id)
	return true


func focused() -> QuestData:
	var id := StringName(GameManager.save_data.focused_quest)
	return get_quest(id) if GameManager.save_data.quests.has(String(id)) else null


func set_focus(id: StringName) -> void:
	GameManager.save_data.focused_quest = String(id) if GameManager.save_data.quests.has(String(id)) else ""
	quest_changed.emit(id)


# --- Progress ---------------------------------------------------------------------

func _on_game_event(id: StringName, data: Dictionary) -> void:
	if not (id in [&"battle_won", &"creature_caught", &"area_entered", &"npc_talked", &"level_up"]):
		return
	if id == &"level_up":
		quest_changed.emit(&"")
		return
	for quest: QuestData in active_quests():
		var before := progress(quest.id)
		var after := QuestRules.apply_event(quest, before, id, data)
		if after != before:
			_store(quest, before, after)


func _on_inventory_changed() -> void:
	for quest: QuestData in active_quests():
		var before := progress(quest.id)
		var after := QuestRules.collected(quest, before, GameManager.get_item_count)
		if after != before:
			_store(quest, before, after)


## Saves new progress, with a toast per objective that moved and one when the quest is complete.
func _store(quest: QuestData, before: Array[int], after: Array[int]) -> void:
	(GameManager.save_data.quests[String(quest.id)] as Dictionary)["progress"] = after
	for i: int in after.size():
		if after[i] > before[i]:
			GameManager.toast("%s: %d/%d" % [objective_text(quest.objectives[i]), after[i], quest.objectives[i].count])
	if QuestRules.is_complete(quest, after) and not QuestRules.is_complete(quest, before):
		GameManager.toast("%s complete. Return to %s." % [quest.title, npc_name(quest.turn_in_npc_id)])
		GameManager.emit_event(&"quest_ready", {"quest_id": quest.id})
	GameManager.save_game()
	quest_changed.emit(quest.id)


# --- Text ------------------------------------------------------------------------

static func npc_name(npc_id: StringName) -> String:
	var npc := CreatureDB.get_npc(npc_id)
	return npc.display_name if npc != null else String(npc_id)


static func area_name(area_id: StringName) -> String:
	var area := CreatureDB.get_area(area_id)
	return area.display_name if area != null else String(area_id)


static func species_name(id: StringName) -> String:
	var data := CreatureDB.get_creature(id)
	return data.display_name if data != null else String(id)


## "Leafkit slain", "Sweet Clover", "Pebblepup caught", "Visit Mirefen", "Talk to Farmer Tobin"; a goal on another
## map than the current one ends with that map's name: "Talk to Reeve Corvin (Larkhaven)".
static func objective_text(obj: ObjectiveData) -> String:
	var text := _objective_words(obj)
	var map_id := objective_map(obj)
	var map := CreatureDB.get_map(map_id) if map_id != &"" and map_id != MapManager.current_id() else null
	if map != null:
		text += " (%s)" % map.display_name
	return text


## The map an objective is on: its area's, or the NPC's for talk; &"" when it names no area (any map).
static func objective_map(obj: ObjectiveData) -> StringName:
	if obj.type == ObjectiveData.Type.TALK:
		return CreatureDB.map_of(obj.npc_id)
	var area := CreatureDB.get_area(obj.area_id)
	return area.map_id if area != null else &""


static func _objective_words(obj: ObjectiveData) -> String:
	match obj.type:
		ObjectiveData.Type.KILL:
			return "%s defeated" % species_name(obj.species)
		ObjectiveData.Type.COLLECT:
			var item := CreatureDB.get_item(obj.item_id)
			return item.display_name if item != null else String(obj.item_id)
		ObjectiveData.Type.CATCH:
			return "%s caught" % species_name(obj.species)
		ObjectiveData.Type.VISIT:
			return "Visit %s" % area_name(obj.area_id)
		ObjectiveData.Type.TALK:
			return "Talk to %s" % npc_name(obj.npc_id)
	return ""
