class_name CombatUnit
extends RefCounted
## One creature in world combat: scaled HP, Focus, global cooldown, per-move cooldowns, auto-attack
## swing timer and the current cast. Pure logic, advanced by tick(delta), so tests can step it with fake
## deltas. HP is kept as a float in scaled units (CombatConfig.HP_SCALE per HP) so regen and small hits
## accumulate exactly; every change writes ceil(hp / HP_SCALE) back to the CreatureInstance (saved).
## Focus is spent when an ability fires (instantly, or when its cast completes); a cancelled cast costs none.

enum Use { OK, DEAD, CASTING, GCD, COOLDOWN, FOCUS }

var inst: CreatureInstance
var moves: Array[MoveData] = []
var hp: float = 0.0
var max_hp: float = 1.0
var focus: float = CombatConfig.FOCUS_MAX
var gcd_left: float = 0.0
var swing_left: float = 0.0
var cooldowns: PackedFloat32Array = PackedFloat32Array()
## Move index being cast, or -1.
var cast_index: int = -1
var cast_left: float = 0.0
var cast_total: float = 0.0
## Damage multiplier for attacks this unit makes (PLAYER_ or MOB_DAMAGE_SCALE).
var damage_scale: float = 1.0


static func create(p_inst: CreatureInstance, p_damage_scale: float, max_moves: int = 6) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.inst = p_inst
	unit.damage_scale = p_damage_scale
	var all := BattleState.moves_of(p_inst)
	for i: int in mini(all.size(), max_moves):
		unit.moves.append(all[i])
	unit.cooldowns.resize(unit.moves.size())
	unit.cooldowns.fill(0.0)
	unit.sync_from_instance()
	return unit


## Re-reads HP from the creature (call when it becomes active, e.g. after healing at the shrine).
func sync_from_instance() -> void:
	max_hp = float(inst.get_max_hp()) * CombatConfig.HP_SCALE
	hp = minf(float(inst.current_hp) * CombatConfig.HP_SCALE, max_hp)


## After a level-up: the scaled max follows the new max HP, and current HP rises by the gain
## (CreatureInstance.add_xp already raised current_hp by the same amount for a living creature).
func refresh_max_hp() -> void:
	var new_max: float = float(inst.get_max_hp()) * CombatConfig.HP_SCALE
	if not is_dead():
		hp = minf(hp + (new_max - max_hp), new_max)
	max_hp = new_max
	_write_back()


func is_dead() -> bool:
	return hp <= 0.0


func hp_ratio() -> float:
	return clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)


func is_casting() -> bool:
	return cast_index >= 0


func take_damage(amount: float) -> void:
	hp = maxf(0.0, hp - amount)
	_write_back()


## Heals scaled units (fractions accumulate). Dead units are not healed.
func heal(amount: float) -> void:
	if is_dead():
		return
	hp = minf(max_hp, hp + amount)
	_write_back()


func heal_full() -> void:
	hp = max_hp
	_write_back()


## Advances timers and regenerates Focus. Returns the index of a cast that completed this tick
## (the caller resolves it; Focus and cooldown are already applied), or -1.
func tick(delta: float, in_combat: bool) -> int:
	gcd_left = maxf(0.0, gcd_left - delta)
	swing_left = maxf(0.0, swing_left - delta)
	for i: int in cooldowns.size():
		if cooldowns[i] > 0.0:
			cooldowns[i] = maxf(0.0, cooldowns[i] - delta)
	var regen: float = CombatConfig.FOCUS_REGEN_IN if in_combat else CombatConfig.FOCUS_REGEN_OUT
	focus = minf(CombatConfig.FOCUS_MAX, focus + regen * delta)
	if cast_index >= 0:
		cast_left -= delta
		if cast_left <= 0.0:
			var done: int = cast_index
			cast_index = -1
			cast_left = 0.0
			_spend(done)
			return done
	return -1


func can_use(index: int) -> Use:
	if is_dead():
		return Use.DEAD
	if cast_index >= 0:
		return Use.CASTING
	if gcd_left > 0.0:
		return Use.GCD
	if cooldowns[index] > 0.0:
		return Use.COOLDOWN
	if focus < CombatMath.focus_cost(moves[index]):
		return Use.FOCUS
	return Use.OK


## Starts ability `index` (check can_use first). Returns true if it fires now (instant: Focus and
## cooldown applied, the caller resolves the hit), false if a cast started (resolve when tick() returns it).
func begin(index: int) -> bool:
	gcd_left = CombatConfig.GCD
	var cast: float = CombatMath.cast_time(moves[index])
	if cast <= 0.0:
		_spend(index)
		return true
	cast_index = index
	cast_total = cast
	cast_left = cast
	return false


## Stops the current cast (moving, target lost). No Focus or cooldown is spent.
func cancel_cast() -> void:
	cast_index = -1
	cast_left = 0.0


## True when the auto-attack swing is ready; restarts the swing timer.
func take_swing() -> bool:
	if swing_left > 0.0 or is_dead():
		return false
	swing_left = CombatConfig.SWING_TIME
	return true


func _spend(index: int) -> void:
	focus = maxf(0.0, focus - CombatMath.focus_cost(moves[index]))
	cooldowns[index] = CombatMath.cooldown(moves[index])


func _write_back() -> void:
	inst.current_hp = 0 if hp <= 0.0 else mini(inst.get_max_hp(), ceili(hp / CombatConfig.HP_SCALE))
