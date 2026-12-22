class_name GateData
extends Resource
## A way from one map to another (MapData.gates, written by tools/generate_quests.py from the map's config). Walking
## into its trigger asks "Travel to <map>?"; yes loads the target map and puts the trainer at the target gate's
## arrival point, facing away from it.

## Map-prefixed, e.g. "route1.east_gate".
@export var id: StringName
@export var display_name: String = ""
## Centre of the trigger (world position on this map).
@export var position: Vector3
@export var radius: float = 3.5
## Where it leads: a map id and a gate id on that map.
@export var target_map: StringName
@export var target_gate: StringName
## Where travellers arriving through this gate stand, outside its trigger, and which way they face (radians).
@export var arrival_position: Vector3
@export var arrival_yaw: float = 0.0
## A quest id that must be turned in first ("" = open).
@export var unlock_quest: StringName = &""
## Not empty: the gate never opens and says this ("Road closed, coming soon").
@export var closed_text: String = ""


func is_closed() -> bool:
	return not closed_text.is_empty()


## Open: not closed, and its quest (if any) is done, or the F1 "Open all gates" switch is on.
func is_open() -> bool:
	if is_closed():
		return false
	return unlock_quest.is_empty() or MapManager.gates_forced_open \
		or GameManager.save_data.completed_quests.has(String(unlock_quest))
