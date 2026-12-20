class_name CompanionAI
extends RefCounted
## What an AI-controlled creature does next, by role. Pure decisions on CombatUnits (no nodes), so world combat and
## CombatSim share them and tests can step them. The caller decides ranges and lands the ability.
## - Tank: Taunt a mob that attacks an ally, Guard when hurt, else attack (keeping Focus for both).
## - Healer: Heal the weakest ally when badly hurt, Renew a lightly hurt one, attack only with Focus to spare.
## - Damage: Burst when ready, else the strongest ready attack.

## Set by decide(): the ally a friendly ability goes to, and whether the ability is for the mob that is loose.
var ally: CombatUnit = null
var at_loose_mob: bool = false


## The index of the ability `unit` should start now, or -1. `allies`: living creatures it can reach, itself
## included. `has_enemy`: it has a target in reach. `loose`: some mob in Taunt reach attacks another creature.
func decide(unit: CombatUnit, allies: Array[CombatUnit], has_enemy: bool, loose: bool) -> int:
	ally = null
	at_loose_mob = false
	if unit.is_dead() or unit.is_casting() or unit.gcd_left > 0.0:
		return -1
	var reserve: float = 0.0
	match unit.inst.data.role:
		CreatureData.Role.TANK:
			if loose:
				var taunt: int = ready_of_kind(unit, MoveData.Kind.TAUNT)
				if taunt >= 0:
					at_loose_mob = true
					return taunt
			if has_enemy and unit.hp_ratio() < CombatConfig.TANK_GUARD_BELOW and not unit.guard.is_active():
				var guard: int = ready_of_kind(unit, MoveData.Kind.MITIGATE)
				if guard >= 0:
					ally = unit
					return guard
			reserve = CombatConfig.TANK_FOCUS_RESERVE
		CreatureData.Role.HEALER:
			var weakest := CombatRules.weakest(allies)
			if weakest != null and weakest.hp_ratio() < CombatConfig.HEAL_BELOW:
				var heal: int = ready_of_kind(unit, MoveData.Kind.HEAL)
				if heal >= 0:
					ally = weakest
					return heal
			var renew: int = ready_of_kind(unit, MoveData.Kind.HOT)
			if renew >= 0:
				for u: CombatUnit in allies:
					if not u.is_dead() and u.hp_ratio() < CombatConfig.RENEW_BELOW and not u.renew.is_active() \
							and (ally == null or u.hp_ratio() < ally.hp_ratio()):
						ally = u
				if ally != null:
					return renew
			reserve = CombatConfig.HEALER_ATTACK_FOCUS if allies.size() > 1 else CombatConfig.HEALER_SOLO_FOCUS
		CreatureData.Role.DAMAGE:
			if has_enemy:
				var burst: int = ready_of_kind(unit, MoveData.Kind.BUFF_DAMAGE)
				if burst >= 0:
					ally = unit
					return burst
	return strongest_attack(unit, reserve) if has_enemy else -1


## First usable ability of `kind`, or -1.
static func ready_of_kind(unit: CombatUnit, kind: MoveData.Kind) -> int:
	for i: int in unit.moves.size():
		if unit.moves[i].kind == kind and unit.can_use(i) == CombatUnit.Use.OK:
			return i
	return -1


## The usable damage ability with the most power that leaves at least `reserve` Focus, or -1.
static func strongest_attack(unit: CombatUnit, reserve: float) -> int:
	var best: int = -1
	for i: int in unit.moves.size():
		var move: MoveData = unit.moves[i]
		if move.kind != MoveData.Kind.DAMAGE or unit.can_use(i) != CombatUnit.Use.OK:
			continue
		if unit.focus - CombatMath.focus_cost(move) < reserve:
			continue
		if best < 0 or move.power > unit.moves[best].power:
			best = i
	return best
