class_name CompanionDriver
extends RefCounted
## Plays the creatures of the trio you don't control during a fight: picks a target, walks into reach, swings, and
## starts what CompanionAI decides through WorldCombat, under the same GCD, cooldown, Focus, range and facing rules
## as you. Thinks every THINK seconds per creature, staggered; walking and turning are the CreatureAvatar's job.
## Companions only fight mobs that are already in the fight: they never pull.

const THINK: float = 0.2
## They stop at this share of their reach and start walking again past WALK_AT, so they don't shuffle.
const STOP_AT: float = 0.7
const WALK_AT: float = 0.9
## Distance kept to the controlled creature with nothing to fight.
const IDLE_DISTANCE: float = 3.0

## Tests turn this off to stage fights by hand.
static var enabled: bool = true

var combat: WorldCombat
## By slot: the mob each companion fights.
var targets: Array[WildMob] = [null, null, null]
var _ai := CompanionAI.new()
var _wait: PackedFloat32Array = PackedFloat32Array([0.0, THINK / 3.0, THINK * 2.0 / 3.0])


func _init(p_combat: WorldCombat) -> void:
	combat = p_combat


func tick(delta: float) -> void:
	if not enabled:
		return
	for u: CombatUnit in combat.units:
		if not WorldCombat.is_up(u) or u.slot == combat.controlled:
			continue
		_wait[u.slot] -= delta
		if _wait[u.slot] <= 0.0:
			_wait[u.slot] = maxf(_wait[u.slot] + THINK, 0.0)
			_think(u)
		var mob: WildMob = targets[u.slot]
		if can_hit(u, mob) and u.take_swing():
			combat.avatars[u.slot].play_attack()
			combat._resolve_hit(CombatMath.auto_move(), u, mob)


## In reach of its basic attack and faced.
func can_hit(u: CombatUnit, mob: WildMob) -> bool:
	if mob == null or not mob.is_hostile_target():
		return false
	var body: CreatureAvatar = combat.avatars[u.slot]
	return WorldCombat._flat_dist(body, mob) <= CombatMath.attack_range(u.inst) \
		and CombatMath.is_facing(body.global_position, body.forward(), mob.global_position, CombatConfig.FACING_HALF_ANGLE)


func _think(u: CombatUnit) -> void:
	var body: CreatureAvatar = combat.avatars[u.slot]
	var mob := pick_target(u)
	targets[u.slot] = mob
	body.face_at = mob
	if u.is_casting():
		body.goal = body.global_position
		var aimed: WildMob = combat._cast_mob[u.slot]
		if u.moves[u.cast_index].needs_enemy() and (aimed == null or not aimed.is_hostile_target()):
			u.cancel_cast()
		return
	_walk(u, body, mob)
	var loose: WildMob = _loose_mob(u) if u.inst.data.role == CreatureData.Role.TANK else null
	var allies := combat.allies_in_range(u, CombatMath.attack_range(u.inst))
	var i: int = _ai.decide(u, allies, can_hit(u, mob), loose != null)
	if i < 0:
		return
	if CombatMath.cast_time(u.moves[i]) > 0.0:
		body.goal = body.global_position
	combat.start_ability(u, i, loose if _ai.at_loose_mob else mob, _ai.ally)


## Your target once it is in the fight, else the mob on the creature you control, else the nearest in the fight.
func pick_target(u: CombatUnit) -> WildMob:
	if combat.target != null and combat.engaged.has(combat.target) and combat.target.is_hostile_target():
		return combat.target
	var body: CreatureAvatar = combat.avatars[u.slot]
	var best: WildMob = null
	var best_d: float = INF
	for mob: WildMob in combat.engaged:
		if not mob.is_hostile_target():
			continue
		var d: float = WorldCombat._flat_dist(body, mob)
		if mob.target_slot() == combat.controlled:
			d -= 1000.0
		if d < best_d:
			best = mob
			best_d = d
	return best


## A mob in Taunt reach that attacks someone else and isn't taunted already (null when none).
func _loose_mob(u: CombatUnit) -> WildMob:
	var taunt: int = CompanionAI.ready_of_kind(u, MoveData.Kind.TAUNT)
	if taunt < 0:
		return null
	var body: CreatureAvatar = combat.avatars[u.slot]
	var reach: float = CombatMath.ability_range(u.moves[taunt], u.inst)
	for mob: WildMob in combat.engaged:
		if mob.is_hostile_target() and mob.target_slot() != u.slot and mob.threat.forced < 0 \
				and WorldCombat._flat_dist(body, mob) <= reach:
			if CombatMath.is_facing(body.global_position, body.forward(), mob.global_position, CombatConfig.FACING_HALF_ANGLE):
				return mob
	return null


## Sets where the body goes: a hurt ally out of a healer's reach first, then into reach of the target, else near you.
func _walk(u: CombatUnit, body: CreatureAvatar, mob: WildMob) -> void:
	var to: Node3D = mob
	var reach: float = CombatMath.attack_range(u.inst)
	if u.inst.data.role == CreatureData.Role.HEALER:
		var weakest := CombatRules.weakest(combat.units)
		if weakest != null and weakest.hp_ratio() < CombatConfig.RENEW_BELOW \
				and WorldCombat._flat_dist(body, combat.avatars[weakest.slot]) > reach * WALK_AT:
			to = combat.avatars[weakest.slot]
	if to == null:
		to = combat.avatar
		reach = IDLE_DISTANCE / STOP_AT
	var d: float = WorldCombat._flat_dist(body, to)
	var walking: bool = body.goal.distance_squared_to(body.global_position) > 0.2
	if d > reach * (STOP_AT if walking else WALK_AT):
		var away := Vector3(body.global_position.x - to.global_position.x, 0.0, body.global_position.z - to.global_position.z) / d
		body.goal = to.global_position + away * reach * STOP_AT * 0.95
	else:
		body.goal = body.global_position
