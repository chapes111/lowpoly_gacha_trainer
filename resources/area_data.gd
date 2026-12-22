class_name AreaData
extends Resource
## A themed part of the world (a circle on the map) with its own species, level band and spawn camps. One .tres per
## area in resources/areas/, written by tools/generate_camps.py and found through CreatureDB.get_areas().

@export var id: StringName
## The map it is on; Route 1's areas leave it at the default (their ids carry no map prefix).
@export var map_id: StringName = &"route1"
@export var display_name: String = ""
@export var center: Vector2
@export var radius: float = 80.0
@export var min_level: int = 1
@export var max_level: int = 1
## What its species have in common, e.g. "Grass".
@export var theme: String = ""
@export var camps: Array[SpawnCamp] = []


func contains(pos: Vector3) -> bool:
	return Vector2(pos.x, pos.z).distance_squared_to(center) <= radius * radius


func level_text() -> String:
	return "Lv %d-%d" % [min_level, max_level]


## Every species living here, without repeats.
func get_species() -> Array[CreatureData]:
	var out: Array[CreatureData] = []
	for camp: SpawnCamp in camps:
		for data: CreatureData in camp.species:
			if not out.has(data):
				out.append(data)
	return out
