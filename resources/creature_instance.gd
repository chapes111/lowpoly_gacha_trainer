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


func is_fainted() -> bool:
	return current_hp <= 0


func get_hp_ratio() -> float:
	return clampf(float(current_hp) / float(maxi(1, get_max_hp())), 0.0, 1.0)


func take_damage(amount: int) -> void:
	current_hp = maxi(0, current_hp - amount)


func heal_full() -> void:
	current_hp = get_max_hp()


func _bonus() -> float:
	return 1.0 + DUPLICATE_BONUS * float(duplicates)


func _stat(base: int) -> int:
	var raw: float = float(base * 2 * level) / 100.0 + 5.0
	return int(raw * _bonus())
