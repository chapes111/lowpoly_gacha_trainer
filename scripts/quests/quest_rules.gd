class_name QuestRules
extends RefCounted
## Quest logic with no scene access (the smoke test drives it directly). QuestManager applies it to the save.

enum State { LOCKED, TOO_LOW, AVAILABLE, ACTIVE, COMPLETE, DONE }
## What a quest giver shows over its head. NONE shows nothing.
enum Marker { NONE, TOO_LOW, ACTIVE, AVAILABLE, READY }

## A quest's state for this save and an active creature of `level`.
static func state_of(quest: QuestData, save: SaveData, level: int) -> State:
	var id := String(quest.id)
	if save.completed_quests.has(id):
		return State.DONE
	if save.quests.has(id):
		return State.COMPLETE if is_complete(quest, progress_of(quest, save)) else State.ACTIVE
	for pre: StringName in quest.prerequisites:
		if not save.completed_quests.has(String(pre)):
			return State.LOCKED
	return State.TOO_LOW if level < quest.level_min else State.AVAILABLE


## Progress per objective (zeros when the quest isn't active; padded if objectives were added since it was saved).
static func progress_of(quest: QuestData, save: SaveData) -> Array[int]:
	var out: Array[int] = []
	var saved: Array = (save.quests.get(String(quest.id), {}) as Dictionary).get("progress", [])
	for i: int in quest.objectives.size():
		out.append(mini(int(saved[i]) if i < saved.size() else 0, quest.objectives[i].count))
	return out


static func is_complete(quest: QuestData, progress: Array[int]) -> bool:
	for i: int in quest.objectives.size():
		if progress[i] < quest.objectives[i].count:
			return false
	return true


## Progress after game event `id` (`data` as GameManager.emit_event sends it). Counts stop at each objective's target.
## COLLECT objectives aren't touched here: they follow the inventory (collected()).
static func apply_event(quest: QuestData, progress: Array[int], id: StringName, data: Dictionary) -> Array[int]:
	var out: Array[int] = progress.duplicate()
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		if out[i] < obj.count and _matches(obj, id, data):
			out[i] += 1
	return out


static func _matches(obj: ObjectiveData, id: StringName, data: Dictionary) -> bool:
	match obj.type:
		ObjectiveData.Type.KILL:
			return id == &"battle_won" and _in(obj, data)
		ObjectiveData.Type.CATCH:
			return id == &"creature_caught" and _in(obj, data)
		ObjectiveData.Type.VISIT:
			return id == &"area_entered" and StringName(data.get("area_id", &"")) == obj.area_id
		ObjectiveData.Type.TALK:
			return id == &"npc_talked" and StringName(data.get("npc_id", &"")) == obj.npc_id
	return false


## The right species, in the objective's area when it names one.
static func _in(obj: ObjectiveData, data: Dictionary) -> bool:
	return StringName(data.get("species_id", &"")) == obj.species \
		and (obj.area_id == &"" or StringName(data.get("area_id", &"")) == obj.area_id)


## COLLECT objectives set from the items held (`count_of` maps an item id to the owned count).
static func collected(quest: QuestData, progress: Array[int], count_of: Callable) -> Array[int]:
	var out: Array[int] = progress.duplicate()
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		if obj.type == ObjectiveData.Type.COLLECT:
			out[i] = mini(int(count_of.call(obj.item_id)), obj.count)
	return out


## Quest items a kill (battle_won `data`) may drop: one roll per unfilled COLLECT objective whose species and area match.
static func drops(quest: QuestData, progress: Array[int], data: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		if obj.type == ObjectiveData.Type.COLLECT and progress[i] < obj.count and _in(obj, data) and randf() < obj.drop_chance:
			out.append(obj.item_id)
	return out


## VISIT objectives already met by standing in `area_id` when the quest is accepted.
static func visited_now(quest: QuestData, progress: Array[int], area_id: StringName) -> Array[int]:
	return apply_event(quest, progress, &"area_entered", {"area_id": area_id}) if area_id != &"" else progress


## The marker over `npc_id`: ready to turn in, then a quest on offer, then one in progress ending here, then one
## that needs a higher level. Locked and finished quests show nothing.
static func marker_for(npc_id: StringName, quests: Array[QuestData], save: SaveData, level: int) -> Marker:
	var best := Marker.NONE
	for quest: QuestData in quests:
		var state := state_of(quest, save, level)
		var m := Marker.NONE
		if state == State.COMPLETE and quest.turn_in_npc_id == npc_id:
			m = Marker.READY
		elif state == State.AVAILABLE and quest.giver_npc_id == npc_id:
			m = Marker.AVAILABLE
		elif state == State.ACTIVE and quest.turn_in_npc_id == npc_id:
			m = Marker.ACTIVE
		elif state == State.TOO_LOW and quest.giver_npc_id == npc_id:
			m = Marker.TOO_LOW
		best = maxi(best, m) as Marker
	return best


## The quests to list when talking to `npc_id`: on offer from it, or active / ready to turn in with it.
static func quests_at(npc_id: StringName, quests: Array[QuestData], save: SaveData, level: int) -> Array[QuestData]:
	var out: Array[QuestData] = []
	for quest: QuestData in quests:
		var state := state_of(quest, save, level)
		if (state == State.AVAILABLE and quest.giver_npc_id == npc_id) \
				or ((state == State.ACTIVE or state == State.COMPLETE) and quest.turn_in_npc_id == npc_id):
			out.append(quest)
	return out
