class_name QuestData
extends Resource
## A quest (resources/quests/*.tres, written by tools/generate_quests.py). Ids carry their map: "route1.leafkit_trouble".

@export var id: StringName
@export var map_id: StringName = &"route1"
@export var title: String = ""
## The area the quest log files it under ("" = Journeys).
@export var area_id: StringName = &""
@export var giver_npc_id: StringName
@export var turn_in_npc_id: StringName
## The active creature must be at least this level to accept it.
@export var level_min: int = 1
@export var recommended_level: int = 1
## Quest ids that must be turned in first.
@export var prerequisites: Array[StringName] = []
@export var objectives: Array[ObjectiveData] = []
@export_multiline var offer_text: String = ""
@export_multiline var progress_text: String = ""
@export_multiline var complete_text: String = ""
@export var reward_xp: int = 0
@export var reward_tokens: int = 0
## Item id -> count.
@export var reward_items: Dictionary = {}
