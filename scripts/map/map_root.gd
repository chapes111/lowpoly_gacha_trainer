class_name MapRoot
extends Node3D
## The root of a map scene (scenes/maps/<id>.tscn, written by tools/generate_world.py). Nodes inside the map find
## their MapData through `MapRoot.data_of(self)`, which works before the shell's MapManager is ready.

@export var map_id: StringName = &"route1"


func get_data() -> MapData:
	return CreatureDB.get_map(map_id)


## The MapData of the map scene `node` is in (walking up to its MapRoot); the current map's when it is in none.
static func data_of(node: Node) -> MapData:
	var n: Node = node
	while n != null:
		if n is MapRoot:
			return (n as MapRoot).get_data()
		n = n.get_parent()
	return MapManager.current()
