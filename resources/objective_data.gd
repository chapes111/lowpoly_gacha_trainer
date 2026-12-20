class_name ObjectiveData
extends Resource
## One step of a QuestData. Which fields matter depends on `type`:
## KILL species (+ area_id), COLLECT item_id from species (+ area_id) at drop_chance, CATCH species (+ area_id),
## VISIT area_id, TALK npc_id. When area_id is set, kills, drops and catches count only inside that area.

## Append new types at the end (saved progress is per objective, not per type).
enum Type { KILL, COLLECT, CATCH, VISIT, TALK }

@export var type: Type = Type.KILL
@export var species: StringName = &""
@export var area_id: StringName = &""
@export var item_id: StringName = &""
@export var npc_id: StringName = &""
@export var count: int = 1
## COLLECT: chance that a matching kill drops one quest item.
@export_range(0.0, 1.0) var drop_chance: float = 0.5
