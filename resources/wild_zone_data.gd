class_name WildZoneData
extends Resource
## A wild area's encounter table. TallGrassZone.zone_data points at one of these
## (resources/zones/*.tres); every patch of grass sharing it draws from the same table.

@export var id: StringName
@export var display_name: String = ""
@export var entries: Array[WildEntry] = []
@export_range(0.0, 1.0) var encounter_chance: float = 0.12
## Metres walked in the grass between encounter rolls.
@export var step_distance: float = 2.5
## Text for signs, banners and toasts, e.g. "Lv 8-14".
@export var suggested_level: String = ""
@export_group("World combat")
## True: real-time combat with wild mobs roaming the grass (MobSpawner); no turn-based encounter rolls.
@export var world_combat: bool = false
## Mobs alive at once (species and levels come from `entries`).
@export var spawn_max_alive: int = 6
## Seconds before a killed or caught mob's slot spawns a new one.
@export var spawn_respawn_delay: float = 20.0


## Lowest min_level and highest max_level over all entries.
func level_range() -> Vector2i:
	var lo: int = 0
	var hi: int = 0
	for entry: WildEntry in entries:
		lo = entry.min_level if lo == 0 else mini(lo, entry.min_level)
		hi = maxi(hi, entry.max_level)
	return Vector2i(lo, hi)


func total_weight() -> float:
	var total: float = 0.0
	for entry: WildEntry in entries:
		total += maxf(entry.weight, 0.0)
	return total


## suggested_level if set, else built from the entries.
func level_text() -> String:
	if not suggested_level.is_empty():
		return suggested_level
	var r := level_range()
	return "Lv %d-%d" % [r.x, r.y]
