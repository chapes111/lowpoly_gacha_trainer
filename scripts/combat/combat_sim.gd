class_name CombatSim
extends RefCounted
## Headless real-time duel (no positions: both sides always in range) using the same CombatUnit and
## CombatMath as world combat. The player uses its highest-slot ready ability on every GCD (the tuning
## assumption), the mob auto-attacks and uses one of its first two moves every MOB_ABILITY_INTERVAL.
## Works on copies, so the creatures passed in are not changed.


class Outcome extends RefCounted:
	var player_won: bool = false
	## Seconds until the fight ended (or the time limit).
	var seconds: float = 0.0
	## Fraction of the player creature's max HP lost.
	var hp_lost: float = 0.0


## `facing_uptime` < 1 skips the player's swings and ability starts during a turned-away window at the end of
## every 10 s (0.9 = 1 s of every 10).
static func duel(player: CreatureInstance, wild: CreatureInstance, mob_scale: float = CombatConfig.MOB_DAMAGE_SCALE,
		step: float = 0.1, limit: float = 120.0, facing_uptime: float = 1.0) -> Outcome:
	var p := CombatUnit.create(_copy(player), CombatConfig.PLAYER_DAMAGE_SCALE)
	var m := CombatUnit.create(_copy(wild), mob_scale, 2)
	p.heal_full()
	m.heal_full()
	var mob_timer: float = 2.0
	var out := Outcome.new()
	var t: float = 0.0
	while t < limit:
		t += step
		var done: int = p.tick(step, true)
		if done >= 0:
			_hit(p, m, p.moves[done])
		m.tick(step, true)
		mob_timer -= step
		var facing: bool = fmod(t, 10.0) < 10.0 * facing_uptime
		if facing and p.take_swing():
			_hit(p, m, CombatMath.auto_move())
		for i: int in range(p.moves.size() - 1, -1, -1):
			if facing and p.can_use(i) == CombatUnit.Use.OK:
				if p.begin(i):
					_hit(p, m, p.moves[i])
				break
		if m.is_dead():
			out.player_won = true
			break
		if m.take_swing():
			_hit(m, p, CombatMath.auto_move())
		if mob_timer <= 0.0 and not m.moves.is_empty():
			mob_timer = CombatConfig.MOB_ABILITY_INTERVAL
			_hit(m, p, m.moves[randi() % m.moves.size()])
		if p.is_dead():
			break
	out.seconds = t
	out.hp_lost = 1.0 - p.hp_ratio()
	return out


static func _hit(attacker: CombatUnit, defender: CombatUnit, move: MoveData) -> void:
	var h := CombatMath.roll(attacker.inst, defender.inst, move, attacker.damage_scale)
	if h.hit:
		defender.take_damage(float(h.amount))


static func _copy(inst: CreatureInstance) -> CreatureInstance:
	var c := CreatureInstance.create(inst.data, inst.level)
	c.duplicates = inst.duplicates
	return c
