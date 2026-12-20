class_name CombatRules
extends RefCounted
## What abilities do, for world combat and the headless CombatSim alike. Pure: no nodes, no signals.
## CombatMath rolls the hit; this adds roles, active effects, healing and threat.


## One attack. Damage is scaled by the attacker's role and Burst, then by the defender's role and Guard.
## The caller applies it (mobs refuse hits while evading).
static func roll_damage(attacker: CombatUnit, defender: CombatUnit, move: MoveData, extra: float = 1.0) -> CombatMath.Hit:
	return CombatMath.roll(attacker.inst, defender.inst, move, attacker.damage_scale * attacker.damage_mult(move)
		* extra * defender.damage_taken_mult() / defender.defense_mult())


static func damage_threat(attacker: CombatUnit, amount: float, move: MoveData) -> float:
	return (amount + move.threat_bonus) * attacker.threat_mult()


## Full strength of a HEAL, or of a HOT over its whole duration, in scaled HP.
static func heal_amount(caster: CombatUnit, move: MoveData) -> float:
	return caster.max_hp * move.magnitude * caster.heal_mult()


## Threat for `healed` HP actually restored, per engaged mob.
static func heal_threat(caster: CombatUnit, healed: float, engaged: int) -> float:
	return healed * CombatConfig.HEAL_THREAT * caster.threat_mult() / float(maxi(engaged, 1))


## Applies a friendly ability (everything but DAMAGE and TAUNT). Returns the HP restored at once.
static func apply_friendly(caster: CombatUnit, receiver: CombatUnit, move: MoveData) -> float:
	match move.kind:
		MoveData.Kind.HEAL:
			return receiver.heal(heal_amount(caster, move))
		MoveData.Kind.HOT:
			var ticks: float = maxf(1.0, move.duration / CombatConfig.HOT_TICK)
			receiver.renew.start(heal_amount(caster, move) / ticks, move.duration, CombatConfig.HOT_TICK)
			receiver.renew_slot = caster.slot
		MoveData.Kind.MITIGATE:
			receiver.guard.start(move.magnitude, move.duration)
		MoveData.Kind.BUFF_DAMAGE:
			receiver.burst.start(move.magnitude, move.duration)
	return 0.0


## The living unit with the smallest share of HP left (null when none). Ties go to the first.
static func weakest(units: Array[CombatUnit]) -> CombatUnit:
	var best: CombatUnit = null
	for u: CombatUnit in units:
		if u != null and not u.is_dead() and (best == null or u.hp_ratio() < best.hp_ratio() - 0.0001):
			best = u
	return best
