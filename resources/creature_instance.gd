class_name CreatureInstance
extends Resource
## One owned (or wild) creature: a species plus level, HP and gacha duplicate bonus.
## Always construct with CreatureInstance.create() so HP is initialised.

## Each gacha duplicate / re-capture adds this much to every stat.
const DUPLICATE_BONUS: float = 0.05

@export var data: CreatureData
@export var level: int = 5
@export var duplicates: int = 0
@export var current_hp: int = 1
@export var nickname: String = ""
## XP earned toward the next level (see Leveling). Old saves without this field load as 0.
@export var xp: int = 0


static func create(p_data: CreatureData, p_level: int = 5) -> CreatureInstance:
	var inst := CreatureInstance.new()
	inst.data = p_data
	inst.level = p_level
	inst.current_hp = inst.get_max_hp()
	return inst


func get_display_name() -> String:
	return nickname if nickname != "" else data.display_name


func get_max_hp() -> int:
	var raw: float = float(data.base_hp * 2 * level) / 100.0 + float(level) + 10.0
	return int(raw * _bonus())


func get_attack() -> int:
	return _stat(data.base_attack)


func get_defense() -> int:
	return _stat(data.base_defense)


func get_speed() -> int:
	return _stat(data.base_speed)


## World-combat abilities unlocked at the current level, in hotbar order (tackle if the species has no kit).
func get_abilities() -> Array[MoveData]:
	var out: Array[MoveData] = []
	for i: int in data.unlocked_count(level):
		var move := CreatureDB.get_move(StringName(data.kit_ids[i]))
		if move != null:
			out.append(move)
	if out.is_empty():
		out.append(CreatureDB.get_move(&"tackle"))
	return out


## Kit entry `i` while it is still locked (null when it is unlocked, or past the species' cap).
func get_locked_ability(i: int) -> MoveData:
	if i < data.unlocked_count(level) or i >= data.kit_ids.size():
		return null
	return CreatureDB.get_move(StringName(data.kit_ids[i]))


func is_fainted() -> bool:
	return current_hp <= 0


func get_hp_ratio() -> float:
	return clampf(float(current_hp) / float(maxi(1, get_max_hp())), 0.0, 1.0)


func take_damage(amount: int) -> void:
	current_hp = maxi(0, current_hp - amount)


func heal_full() -> void:
	current_hp = get_max_hp()


## Adds battle XP and applies level-ups (Leveling curve). Each level-up raises current HP by the
## max-HP gain (no full heal); a fainted creature stays at 0 HP. Max-level creatures earn nothing.
## Returns the number of levels gained.
func add_xp(amount: int) -> int:
	if level >= Leveling.MAX_LEVEL:
		xp = 0
		return 0
	xp += maxi(0, amount)
	var gained: int = 0
	while level < Leveling.MAX_LEVEL and xp >= Leveling.xp_to_next(level):
		xp -= Leveling.xp_to_next(level)
		var old_max: int = get_max_hp()
		level += 1
		gained += 1
		if not is_fainted():
			current_hp += get_max_hp() - old_max
	if level >= Leveling.MAX_LEVEL:
		xp = 0
	return gained


func _bonus() -> float:
	return 1.0 + DUPLICATE_BONUS * float(duplicates)


func _stat(base: int) -> int:
	var raw: float = float(base * 2 * level) / 100.0 + 5.0
	return int(raw * _bonus())
