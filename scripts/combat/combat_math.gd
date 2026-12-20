class_name CombatMath
extends RefCounted
## Real-time damage and ability numbers. Wraps the turn-based formula (BattleState.calc_damage: level,
## attack/defense, type chart, same-element bonus, 0.85-1.0 variance) instead of copying it, and adds a
## hit roll from the move's accuracy, a crit, and the per-side real-time scale (CombatConfig).


class Hit extends RefCounted:
	var hit: bool = false
	var crit: bool = false
	## Damage in scaled HP units (CombatConfig.HP_SCALE per HP). Not rounded: at low levels rounding would eat
	## small modifiers such as Guard.
	var amount: float = 0.0
	## Type effectiveness of the move against the defender.
	var effectiveness: float = 1.0


static var _auto_move: MoveData = null


## The auto-attack: a Normal move of CombatConfig.AUTO_POWER that never misses.
static func auto_move() -> MoveData:
	if _auto_move == null:
		_auto_move = MoveData.new()
		_auto_move.id = &"auto_attack"
		_auto_move.display_name = "Attack"
		_auto_move.element = CreatureData.Element.NORMAL
		_auto_move.power = CombatConfig.AUTO_POWER
		_auto_move.accuracy = 1.0
	return _auto_move


static func cooldown(move: MoveData) -> float:
	if move.cooldown >= 0.0:
		return move.cooldown
	return 0.0 if move.power <= CombatConfig.NO_COOLDOWN_MAX_POWER else float(move.power) / 10.0


static func cast_time(move: MoveData) -> float:
	if move.cast_time >= 0.0:
		return move.cast_time
	if move.power >= CombatConfig.CAST_LONG_MIN_POWER:
		return CombatConfig.CAST_LONG
	if move.power >= CombatConfig.CAST_SHORT_MIN_POWER:
		return CombatConfig.CAST_SHORT
	return 0.0


static func focus_cost(move: MoveData) -> float:
	if move.focus_cost >= 0.0:
		return move.focus_cost
	return float(move.power) * CombatConfig.FOCUS_PER_POWER


static func ability_range(move: MoveData, attacker: CreatureInstance) -> float:
	return move.ability_range if move.ability_range >= 0.0 else attack_range(attacker)


## An owned creature's reach: the species' own, else its role's. Wild mobs use CombatConfig.MOB_ATTACK_RANGE.
static func attack_range(inst: CreatureInstance) -> float:
	if inst.data.attack_range >= 0.0:
		return inst.data.attack_range
	return CreatureDB.get_role(inst.data.role).default_range


## calc_damage() in scaled real-time units, before the hit and crit rolls (draws its variance from randf).
static func scaled_base(attacker: CreatureInstance, defender: CreatureInstance, move: MoveData, side_scale: float) -> float:
	return float(BattleState.calc_damage(attacker, defender, move)) * CombatConfig.HP_SCALE * side_scale


## One attack: hit roll, then damage with a possible crit. `side_scale` is PLAYER_ or MOB_DAMAGE_SCALE.
static func roll(attacker: CreatureInstance, defender: CreatureInstance, move: MoveData, side_scale: float) -> Hit:
	var out := Hit.new()
	out.effectiveness = CreatureData.effectiveness(move.element, defender.data.element)
	if randf() > move.accuracy:
		return out
	out.hit = true
	var amount: float = scaled_base(attacker, defender, move, side_scale)
	if randf() < CombatConfig.CRIT_CHANCE:
		out.crit = true
		amount *= CombatConfig.CRIT_MULT
	out.amount = maxf(1.0, amount)
	return out


## Nameplate / target-frame colour for a mob `diff` levels above (positive) or below your creature.
## True when `to` lies within `half_angle_deg` of `forward` as seen from `from` (flat XZ, boundary inclusive).
## A target on top of the attacker counts as faced.
static func is_facing(from: Vector3, forward: Vector3, to: Vector3, half_angle_deg: float) -> bool:
	var dir := Vector2(to.x - from.x, to.z - from.z)
	if dir.length() < 0.01:
		return true
	var fwd := Vector2(forward.x, forward.z)
	if fwd.length() < 0.0001:
		return false
	return fwd.normalized().dot(dir.normalized()) >= cos(deg_to_rad(half_angle_deg)) - 1e-5


static func level_color(diff: int) -> Color:
	if diff <= -5:
		return Color(0.62, 0.62, 0.62)
	if diff <= -3:
		return Color(0.35, 0.85, 0.35)
	if diff <= 2:
		return Color(1.0, 0.85, 0.2)
	return Color(1.0, 0.3, 0.25)
