class_name CreatureDB
extends RefCounted
## Lazy registry of every CreatureData / MoveData .tres found in res://resources/.
## Add a new .tres file and it is picked up automatically (gacha pool + wild zone).

const CREATURE_DIR: String = "res://resources/creatures/"
const MOVE_DIR: String = "res://resources/moves/"

static var _creatures: Dictionary = {}
static var _moves: Dictionary = {}
static var _loaded: bool = false


static func get_creature(id: StringName) -> CreatureData:
	_ensure_loaded()
	return _creatures.get(id) as CreatureData


static func get_move(id: StringName) -> MoveData:
	_ensure_loaded()
	return _moves.get(id) as MoveData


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
