class_name MapManager
extends Node
## Holds the current map: the shell's "Map" node (a scenes/maps/<id>.tscn) and its MapData. Game code asks
## `MapManager.current()` for the map's rules (safe zones, town name, areas) instead of hard-coding Route 1, and
## `MapManager.is_safe()` for the safe zones. With no MapManager in the tree (unit tests), Route 1 is current.

signal map_changed(map: MapData)

const DEFAULT_MAP: StringName = &"route1"
const MAP_NODE: String = "Map"

static var _current: MapData = null

var map_node: MapRoot = null


func _enter_tree() -> void:
	add_to_group(&"map_manager")


func _ready() -> void:
	map_node = get_parent().get_node_or_null(MAP_NODE) as MapRoot
	_current = map_node.get_data() if map_node != null else CreatureDB.get_map(DEFAULT_MAP)


func _exit_tree() -> void:
	_current = null


## The current map (Route 1 when no MapManager has set one).
static func current() -> MapData:
	if _current == null:
		return CreatureDB.get_map(DEFAULT_MAP)
	return _current


static func current_id() -> StringName:
	var map := current()
	return map.id if map != null else DEFAULT_MAP


## Inside one of the current map's safe zones: no aggro, no engaging; chasing mobs evade at its edge.
static func is_safe(pos: Vector3) -> bool:
	var map := current()
	return map != null and map.is_safe(pos)


## A node of the current map by its path inside the map scene ("Town/Merchant"), or null.
func map_node_at(path: String) -> Node:
	return map_node.get_node_or_null(path) if map_node != null else null


## Where a whiteout, a fall or a new game puts the trainer on the current map.
func spawn_point() -> Vector3:
	var marker := map_node_at("SpawnPoint") as Marker3D
	return marker.global_position if marker != null else current().spawn
