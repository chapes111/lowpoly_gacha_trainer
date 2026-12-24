class_name CombatUnit
extends RefCounted
## One creature in world combat: scaled HP, Focus, global cooldown, per-move cooldowns, auto-attack
## swing timer and the current cast. Pure logic, advanced by tick(delta), so tests can step it with fake
## deltas. HP is kept as a float in scaled units (CombatConfig.HP_SCALE per HP) so regen and small hits
## accumulate exactly; every change writes ceil(hp / HP_SCALE) back to the CreatureInstance (saved).
## Focus is spent when an ability fires (instantly, or when its cast completes); a cancelled cast costs none.
## An owned creature (create_owned) uses its kit and its role's multipliers; its combat max HP includes the role's
## hp_mult, and current_hp is written back as the same share of the normal maximum, so the save is unchanged.
## Wild mobs (create) have no role.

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
## Extra max HP of a ranked mob (MobRank).
var hp_mult: float = 1.0
## Place in the active trio (-1 for wild mobs).
var slot: int = -1
## Null for wild mobs.
var role: RoleData = null
## Active effects, reused for the whole life of the unit.
var guard := StatusEffect.new()
var burst := StatusEffect.new()
var renew := StatusEffect.new()
## Trio slot of whoever cast the running Renew (its ticks are that creature's threat), or -1.
var renew_slot: int = -1
## HP the last tick()'s Renew restored (0 on most ticks).
var renewed: float = 0.0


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


## One of the player's creatures: role multipliers and its unlocked kit.
static func create_owned(p_inst: CreatureInstance) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.inst = p_inst
	unit.role = CreatureDB.get_role(p_inst.data.role)
	unit.damage_scale = CombatConfig.PLAYER_DAMAGE_SCALE
	unit.refresh_abilities()
	unit.sync_from_instance()
	return unit


## Adds abilities unlocked since (level-up). Unlocks only append, so running cooldowns keep their slot.
## Returns the new ones.
func refresh_abilities() -> Array[MoveData]:
	var all := inst.get_abilities()
	var added: Array[MoveData] = all.slice(moves.size())
	moves = all
	cooldowns.resize(moves.size())
	return added


func damage_mult(move: MoveData) -> float:
	var by_role: float = 1.0
	if role != null:
		by_role = role.auto_damage_mult if move == CombatMath.auto_move() else role.damage_mult
	return by_role * (1.0 + (burst.magnitude if burst.is_active() else 0.0))


func defense_mult() -> float:
	return role.defense_mult if role != null else 1.0


func damage_taken_mult() -> float:
	return 1.0 - guard.magnitude if guard.is_active() else 1.0


func heal_mult() -> float:
	return role.heal_mult if role != null else 1.0


func threat_mult() -> float:
	return role.threat_mult if role != null else 1.0


func _full_hp() -> float:
	return float(inst.get_max_hp()) * CombatConfig.HP_SCALE * (role.hp_mult if role != null else 1.0) * hp_mult


## Re-reads HP from the creature (call when it becomes active, e.g. after healing at the shrine).
func sync_from_instance() -> void:
	max_hp = _full_hp()
	hp = minf(float(inst.current_hp) / float(maxi(inst.get_max_hp(), 1)) * max_hp, max_hp)


## After a level-up: the scaled max follows the new max HP, and current HP rises by the gain
## (CreatureInstance.add_xp already raised current_hp by the same amount for a living creature).
func refresh_max_hp() -> void:
	var new_max: float = _full_hp()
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
	if hp <= 0.0:
		clear_effects()
	_write_back()


func clear_effects() -> void:
	guard.clear()
	burst.clear()
	renew.clear()
	renew_slot = -1


## Heals scaled units (fractions accumulate). Dead units are not healed. Returns the HP actually restored.
func heal(amount: float) -> float:
	if is_dead():
		return 0.0
	var before: float = hp
	hp = minf(max_hp, hp + amount)
	_write_back()
	return hp - before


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
	_tick_effects(delta)
	if cast_index >= 0:
		cast_left -= delta
		if cast_left <= 0.0:
			var done: int = cast_index
			cast_index = -1
			cast_left = 0.0
			_spend(done)
			return done
	return -1


func _tick_effects(delta: float) -> void:
	renewed = 0.0
	guard.left = maxf(0.0, guard.left - delta)
	burst.left = maxf(0.0, burst.left - delta)
	if not renew.is_active():
		return
	renew.left -= delta
	renew.tick_left -= delta
	if renew.tick_left <= 0.0001:
		renew.tick_left += CombatConfig.HOT_TICK
		renewed = heal(renew.magnitude)
	if renew.left <= 0.0001:
		renew.clear()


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


## Stops the current cast (moving, target lost). No Focus or cooldown is spent, and the GCD it started is given back.
func cancel_cast() -> void:
	if cast_index >= 0:
		gcd_left = 0.0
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
	var normal_max: int = inst.get_max_hp()
	inst.current_hp = 0 if hp <= 0.0 else clampi(ceili(hp / max_hp * float(normal_max) - 0.0001), 1, normal_max)
