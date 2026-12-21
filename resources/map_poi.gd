class_name MapPoi
extends Resource
## A point of interest on a map (village, quest hub, gate). Part of a MapData; written by tools/generate_quests.py.

enum Kind { VILLAGE, HUB, GATE }

## Map-prefixed id, e.g. "route1.hub_brightfield_farmstead"; stored in SaveData.discovered_pois once found.
@export var id: StringName
@export var display_name: String = ""
@export var kind: Kind = Kind.HUB
## World x/z.
@export var position: Vector2
## NpcData.hub of the quest givers standing here ("" = none).
@export var hub: String = ""
## Walking this close discovers it.
@export var discover_radius: float = 40.0
## Known from the start (the village).
@export var always_known: bool = false
