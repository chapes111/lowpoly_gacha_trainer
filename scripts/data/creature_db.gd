class_name CreatureDB
extends RefCounted
## Lazy registry of every CreatureData / MoveData .tres found in res://resources/.
## Add a new .tres file and it is picked up automatically (gacha pool; wild zones list species in
## resources/zones/*.tres, see WildZoneData).

const CREATURE_DIR: String = "res://resources/creatures/"
const MOVE_DIR: String = "res://resources/moves/"
const ZONE_DIR: String = "res://resources/zones/"
const AREA_DIR: String = "res://resources/areas/"
const ROLE_DIR: String = "res://resources/roles/"
const QUEST_DIR: String = "res://resources/quests/"
const NPC_DIR: String = "res://resources/npcs/"
const ITEM_DIR: String = "res://resources/items/"
const MAP_DIR: String = "res://resources/maps/"

static var _creatures: Dictionary = {}
static var _moves: Dictionary = {}
static var _roles: Dictionary = {}
static var _zones: Array[WildZoneData] = []
static var _areas: Array[AreaData] = []
static var _items: Array[ItemData] = []
static var _quests: Array[QuestData] = []
static var _npcs: Dictionary = {}
static var _maps: Dictionary = {}
static var _loaded: bool = false


static func get_creature(id: StringName) -> CreatureData:
	_ensure_loaded()
	return _creatures.get(id) as CreatureData


static func get_move(id: StringName) -> MoveData:
	_ensure_loaded()
	return _moves.get(id) as MoveData


static func get_role(role: CreatureData.Role) -> RoleData:
	_ensure_loaded()
	return _roles.get(role) as RoleData


static func get_all_creatures() -> Array[CreatureData]:
	_ensure_loaded()
	var out: Array[CreatureData] = []
	for data: CreatureData in _creatures.values():
		out.append(data)
	return out


static func get_gacha_pool(tier: CreatureData.Tier) -> Array[CreatureData]:
	var out: Array[CreatureData] = []
	for data: CreatureData in get_all_creatures():
		if data.tier == tier and data.in_gacha_pool:
			out.append(data)
	return out


static func get_wild_pool() -> Array[CreatureData]:
	var out: Array[CreatureData] = []
	for data: CreatureData in get_all_creatures():
		if data.wild_weight > 0.0:
			out.append(data)
	return out


## Every WildZoneData in resources/zones/, sorted by id.
static func get_zones() -> Array[WildZoneData]:
	_ensure_loaded()
	return _zones.duplicate()


## The areas of one map (empty map_id = every map's), lowest level first.
static func get_areas(map_id: StringName = &"") -> Array[AreaData]:
	_ensure_loaded()
	if map_id.is_empty():
		return _areas.duplicate()
	var out: Array[AreaData] = []
	for area: AreaData in _areas:
		if area.map_id == map_id:
			out.append(area)
	return out


static func get_area(id: StringName) -> AreaData:
	_ensure_loaded()
	for area: AreaData in _areas:
		if area.id == id:
			return area
	return null


## The area of a map (empty = the current map) at this point, or null in the wilds between them.
static func area_at(pos: Vector3, map_id: StringName = &"") -> AreaData:
	_ensure_loaded()
	var on_map: StringName = map_id if not map_id.is_empty() else MapManager.current_id()
	for area: AreaData in _areas:
		if area.map_id == on_map and area.contains(pos):
			return area
	return null


## Every quest, by id.
static func get_quests() -> Array[QuestData]:
	_ensure_loaded()
	return _quests.duplicate()


static func get_quest(id: StringName) -> QuestData:
	for quest: QuestData in get_quests():
		if quest.id == id:
			return quest
	return null


## The NPCs of one map (empty map_id = every map's). An NPC's map is its id's prefix ("route1.elder_maren").
static func get_npcs(map_id: StringName = &"") -> Array[NpcData]:
	_ensure_loaded()
	var out: Array[NpcData] = []
	for npc: NpcData in _npcs.values():
		if map_id.is_empty() or map_of(npc.npc_id) == map_id:
			out.append(npc)
	return out


## The map a prefixed id belongs to ("larkhaven.reeve" -> larkhaven); an unprefixed id is Route 1's.
static func map_of(id: StringName) -> StringName:
	var s := String(id)
	var dot: int = s.find(".")
	return StringName(s.left(dot)) if dot > 0 else &"route1"


static func get_npc(id: StringName) -> NpcData:
	_ensure_loaded()
	return _npcs.get(id) as NpcData


## A map by id ("route1"), or null.
static func get_map(id: StringName) -> MapData:
	_ensure_loaded()
	return _maps.get(id) as MapData


static func get_maps() -> Array[MapData]:
	_ensure_loaded()
	var out: Array[MapData] = []
	for map: MapData in _maps.values():
		out.append(map)
	return out


## Every shop item, in shop order (orbs, then heals, then revives; cheapest first).
static func get_items() -> Array[ItemData]:
	_ensure_loaded()
	return _items.duplicate()


static func get_item(id: StringName) -> ItemData:
	for item: ItemData in get_items():
		if item.id == id:
			return item
	return null


static func get_zone(id: StringName) -> WildZoneData:
	for zone: WildZoneData in get_zones():
		if zone.id == id:
			return zone
	return null


## Weighted random entry from a zone's table, or null if it has none.
static func pick_from_zone(zone: WildZoneData) -> WildEntry:
	if zone == null:
		return null
	var total: float = zone.total_weight()
	if total <= 0.0:
		return null
	var roll: float = randf() * total
	var running: float = 0.0
	var last: WildEntry = null
	for entry: WildEntry in zone.entries:
		if entry.species == null or entry.weight <= 0.0:
			continue
		last = entry
		running += entry.weight
		if roll <= running:
			return entry
	return last


## A ready-to-fight wild creature from a zone: weighted species, level within that entry's range.
static func roll_zone_encounter(zone: WildZoneData) -> CreatureInstance:
	var entry := pick_from_zone(zone)
	if entry == null:
		return null
	return CreatureInstance.create(entry.species, randi_range(entry.min_level, maxi(entry.min_level, entry.max_level)))


## Legacy global pool. Only TallGrassZones without zone_data still use this.
## Weighted random pick from the wild pool (uses CreatureData.wild_weight).
static func pick_weighted_wild() -> CreatureData:
	var pool := get_wild_pool()
	if pool.is_empty():
		return null
	var total: float = 0.0
	for data: CreatureData in pool:
		total += data.wild_weight
	var roll: float = randf() * total
	var running: float = 0.0
	for data: CreatureData in pool:
		running += data.wild_weight
		if roll <= running:
			return data
	return pool[0]


## Drops every cached resource (creature models included). GameManager calls this on exit: static vars
## are released after the renderer shuts down, which reports the models' GPU buffers as leaked.
## The next lookup reloads everything, so it is safe to call at any time.
static func unload() -> void:
	_creatures.clear()
	_moves.clear()
	_roles.clear()
	_zones.clear()
	_areas.clear()
	_quests.clear()
	_npcs.clear()
	_items.clear()
	_maps.clear()
	_loaded = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for res: Resource in _load_dir(CREATURE_DIR):
		var data := res as CreatureData
		if data != null:
			_creatures[data.id] = data
	for res: Resource in _load_dir(MOVE_DIR):
		var move := res as MoveData
		if move != null:
			_moves[move.id] = move
	for res: Resource in _load_dir(ROLE_DIR):
		var role := res as RoleData
		if role != null:
			_roles[role.role] = role
	for res: Resource in _load_dir(ZONE_DIR):
		var zone := res as WildZoneData
		if zone != null:
			_zones.append(zone)
	_zones.sort_custom(func(a: WildZoneData, b: WildZoneData) -> bool: return String(a.id) < String(b.id))
	for res: Resource in _load_dir(AREA_DIR):
		var area := res as AreaData
		if area != null:
			_areas.append(area)
	_areas.sort_custom(func(a: AreaData, b: AreaData) -> bool:
		return a.min_level < b.min_level if a.min_level != b.min_level else String(a.id) < String(b.id))
	for res: Resource in _load_dir(QUEST_DIR):
		var quest := res as QuestData
		if quest != null:
			_quests.append(quest)
	_quests.sort_custom(func(a: QuestData, b: QuestData) -> bool: return String(a.id) < String(b.id))
	for res: Resource in _load_dir(NPC_DIR):
		var npc := res as NpcData
		if npc != null:
			_npcs[npc.npc_id] = npc
	for res: Resource in _load_dir(MAP_DIR):
		var map := res as MapData
		if map != null:
			_maps[map.id] = map
	for res: Resource in _load_dir(ITEM_DIR):
		var item := res as ItemData
		if item != null:
			_items.append(item)
	_items.sort_custom(func(a: ItemData, b: ItemData) -> bool:
		return a.price < b.price if a.kind == b.kind else a.kind < b.kind)


static func _load_dir(path: String) -> Array[Resource]:
	var out: Array[Resource] = []
	var dir := DirAccess.open(path)
	if dir == null:
		push_error("CreatureDB: cannot open directory %s" % path)
		return out
	for file_name: String in dir.get_files():
		# Exported builds list resources as "name.tres.remap".
		var clean: String = file_name.trim_suffix(".remap")
		if clean.ends_with(".tres") or clean.ends_with(".res"):
			var res := load(path + clean)
			if res != null:
				out.append(res)
	return out
