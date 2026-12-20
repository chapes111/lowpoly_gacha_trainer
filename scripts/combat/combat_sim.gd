class_name CombatSim
extends RefCounted
## Headless real-time fights (no positions: everyone always in range) using the same CombatUnit, CombatRules,
## ThreatTable and CompanionAI as world combat: every creature plays by its role's AI and focuses one mob at a
## time; mobs auto-attack and use one of their first two moves every MOB_ABILITY_INTERVAL on whoever tops their
## threat. The first creature is the one that pulls. Works on copies, so the creatures passed in are unchanged.


class Outcome extends RefCounted:
	var player_won: bool = false
	## Seconds until the fight ended (or the time limit).
	var seconds: float = 0.0
	## Fraction of the team's combined max HP lost.
	var hp_lost: float = 0.0
	var fainted: int = 0


## One creature against one mob.
static func duel(player: CreatureInstance, wild: CreatureInstance, mob_scale: float = CombatConfig.MOB_DAMAGE_SCALE,
		step: float = 0.1, limit: float = 120.0, facing_uptime: float = 1.0) -> Outcome:
	var team: Array[CreatureInstance] = [player]
	var wilds: Array[CreatureInstance] = [wild]
	return fight(team, wilds, mob_scale, step, limit, facing_uptime)


## `facing_uptime` < 1 skips the team's swings and ability starts during a turned-away window at the end of
## every 10 s (0.9 = 1 s of every 10).
static func fight(team: Array[CreatureInstance], wilds: Array[CreatureInstance],
		mob_scale: float = CombatConfig.MOB_DAMAGE_SCALE, step: float = 0.1, limit: float = 240.0,
		facing_uptime: float = 1.0) -> Outcome:
	var units: Array[CombatUnit] = []
	for inst: CreatureInstance in team:
		var u := CombatUnit.create_owned(_copy(inst))
		u.slot = units.size()
		u.heal_full()
		units.append(u)
	var mobs: Array[CombatUnit] = []
	var threat: Array[ThreatTable] = []
	var targets: PackedInt32Array = PackedInt32Array()
	var timers: PackedFloat32Array = PackedFloat32Array()
	for inst: CreatureInstance in wilds:
		var m := CombatUnit.create(_copy(inst), mob_scale, 2)
		m.heal_full()
		mobs.append(m)
		threat.append(ThreatTable.new())
		targets.append(0)
		timers.append(2.0 + 0.5 * float(timers.size() % 6))
	var ai := CompanionAI.new()
	var cast_at: Array[CombatUnit] = []  # whom each unit's running friendly cast is for
	cast_at.resize(units.size())
	var out := Outcome.new()
	var t: float = 0.0
	while t < limit:
		t += step
		var facing: bool = fmod(t, 10.0) < 10.0 * facing_uptime
		for u: CombatUnit in units:
			if u.is_dead():
				continue
			var focus_mob: int = _first_alive(mobs)
			if focus_mob < 0:
				break
			var done: int = u.tick(step, true)
			if u.renewed > 0.0 and u.renew_slot >= 0:
				_heal_threat(units[u.renew_slot], u.renewed, mobs, threat)
			if done >= 0:
				_land(u, u.moves[done], cast_at[u.slot], focus_mob, mobs, threat)
				focus_mob = _first_alive(mobs)
				if focus_mob < 0:
					break
			if not facing:
				continue
			if u.take_swing():
				_hit(u, focus_mob, CombatMath.auto_move(), mobs, threat)
			var loose: int = -1
			for i: int in mobs.size():
				if not mobs[i].is_dead() and targets[i] != u.slot:
					loose = i
					break
			var pick: int = ai.decide(u, units, true, loose >= 0)
			if pick >= 0:
				cast_at[u.slot] = ai.ally
				var at: int = loose if ai.at_loose_mob else focus_mob
				if u.begin(pick) and not mobs[at].is_dead():
					_land(u, u.moves[pick], ai.ally, at, mobs, threat)
		if _first_alive(mobs) < 0:
			out.player_won = true
			break
		for i: int in mobs.size():
			var m: CombatUnit = mobs[i]
			if m.is_dead():
				continue
			m.tick(step, true)
			threat[i].tick(step)
			var alive: int = 0
			for u: CombatUnit in units:
				if not u.is_dead():
					alive |= 1 << u.slot
			if alive == 0:
				break
			targets[i] = threat[i].pick(targets[i], alive)
			if targets[i] < 0:
				targets[i] = _first_alive(units)
			var victim: CombatUnit = units[targets[i]]
			if m.take_swing():
				_strike(m, victim, CombatMath.auto_move(), threat)
			timers[i] -= step
			if timers[i] <= 0.0:
				timers[i] = CombatConfig.MOB_ABILITY_INTERVAL
				_strike(m, victim, m.moves[randi() % m.moves.size()], threat)
		if _first_alive(units) < 0:
			break
	out.seconds = t
	var hp: float = 0.0
	var full: float = 0.0
	for u: CombatUnit in units:
		hp += u.hp
		full += u.max_hp
		out.fainted += 1 if u.is_dead() else 0
	out.hp_lost = 1.0 - hp / maxf(full, 1.0)
	return out


## Win rate, median seconds and mean HP left over `runs` fights against `count` same-level mobs, cycling through
## `species`: {"wins": 0..1, "seconds", "p90", "hp_left": 0..1 (wins and losses), "fainted": mean}.
static func report(team: Array[CreatureInstance], species: Array[CreatureData], level: int, count: int, runs: int) -> Dictionary:
	var wins: int = 0
	var hp: float = 0.0
	var fainted: float = 0.0
	var times: Array[float] = []
	for run: int in runs:
		var wilds: Array[CreatureInstance] = []
		for i: int in count:
			wilds.append(CreatureInstance.create(species[(run + i) % species.size()], level))
		var o := fight(team, wilds)
		wins += 1 if o.player_won else 0
		times.append(o.seconds)
		hp += 1.0 - o.hp_lost
		fainted += float(o.fainted)
	times.sort()
	return {"wins": float(wins) / runs, "seconds": times[runs / 2], "p90": times[runs * 9 / 10], "hp_left": hp / runs, "fainted": fainted / runs}


static func _first_alive(units: Array[CombatUnit]) -> int:
	for i: int in units.size():
		if not units[i].is_dead():
			return i
	return -1


static func _land(u: CombatUnit, move: MoveData, ally: CombatUnit, mob: int, mobs: Array[CombatUnit], threat: Array[ThreatTable]) -> void:
	match move.kind:
		MoveData.Kind.DAMAGE:
			_hit(u, mob, move, mobs, threat)
		MoveData.Kind.TAUNT:
			threat[mob].taunt(u.slot, move.duration, move.threat_bonus)
		_:
			if ally != null and not ally.is_dead():
				_heal_threat(u, CombatRules.apply_friendly(u, ally, move), mobs, threat)


static func _hit(u: CombatUnit, mob: int, move: MoveData, mobs: Array[CombatUnit], threat: Array[ThreatTable]) -> void:
	if mobs[mob].is_dead():
		return
	var h := CombatRules.roll_damage(u, mobs[mob], move)
	if h.hit:
		mobs[mob].take_damage(h.amount)
		threat[mob].add(u.slot, CombatRules.damage_threat(u, h.amount, move))


static func _heal_threat(healer: CombatUnit, healed: float, mobs: Array[CombatUnit], threat: Array[ThreatTable]) -> void:
	if healed <= 0.0 or healer.is_dead():
		return
	var engaged: int = 0
	for m: CombatUnit in mobs:
		engaged += 0 if m.is_dead() else 1
	for i: int in mobs.size():
		if not mobs[i].is_dead():
			threat[i].add(healer.slot, CombatRules.heal_threat(healer, healed, engaged))


static func _strike(m: CombatUnit, victim: CombatUnit, move: MoveData, threat: Array[ThreatTable]) -> void:
	if victim.is_dead():
		return
	var h := CombatRules.roll_damage(m, victim, move)
	if h.hit:
		victim.take_damage(h.amount)
		if victim.is_dead():
			for t: ThreatTable in threat:
				t.drop(victim.slot)


static func _copy(inst: CreatureInstance) -> CreatureInstance:
	var c := CreatureInstance.create(inst.data, inst.level)
	c.duplicates = inst.duplicates
	return c
