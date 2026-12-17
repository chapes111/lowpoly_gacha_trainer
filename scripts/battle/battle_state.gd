class_name BattleState
extends RefCounted
## Pure turn-based battle logic (no UI). Every player action returns the log lines
## describing what happened so BattleUI can play them back one by one.
##
## Round order: both sides act, faster creature first. Switching, orbs, items and fleeing
## cost your turn (the wild creature gets a free attack). Orbs and items come from the
## inventory (GameManager.use_item / apply_item); tokens are never spent here.
##
## XP (see Leveling): every creature that was active at any point (participants) gets the full reward
## on a win and CAPTURE_SHARE of it on a capture, fainted or not. Fleeing or losing gives nothing.

enum Phase { PLAYER_INPUT, FORCED_SWITCH, WON, LOST, CAUGHT, FLED }

const CATCH_MIN: float = 0.03
const CATCH_MAX: float = 0.95
const DEFAULT_ORB: StringName = &"basic_orb"

var phase: Phase = Phase.PLAYER_INPUT
var party: Array[CreatureInstance] = []
var active: CreatureInstance = null
var wild: CreatureInstance = null
var token_reward: int = 0
var caught_instance: CreatureInstance = null
## Party creatures that were active at any point this battle (they share the XP).
var participants: Array[CreatureInstance] = []
## XP each participant received (0 until a win or capture).
var xp_awarded: int = 0
## One entry per creature that levelled: {"name": String, "old_level": int, "new_level": int}.
var level_ups: Array[Dictionary] = []


func _init(p_party: Array[CreatureInstance], p_wild: CreatureInstance) -> void:
	party = p_party
	wild = p_wild
	active = _first_alive()
	_add_participant(active)


func is_over() -> bool:
	return phase == Phase.WON or phase == Phase.LOST or phase == Phase.CAUGHT or phase == Phase.FLED


func get_active_moves() -> Array[MoveData]:
	return _moves_of(active)


## Orb success chance, grows as the wild creature's HP drops.
## Chance that an orb with catch multiplier `multiplier` captures the wild creature right now.
func catch_chance(multiplier: float = 1.0) -> float:
	return catch_chance_for(wild.data.catch_rate, wild.get_hp_ratio(), multiplier)


## The catch formula on its own (also used by Economy.report()).
static func catch_chance_for(catch_rate: float, hp_ratio: float, multiplier: float = 1.0) -> float:
	var missing: float = 1.0 - hp_ratio
	return clampf(catch_rate * (0.5 + 1.5 * missing) * multiplier, CATCH_MIN, CATCH_MAX)


# --- Player actions ---------------------------------------------------------

func player_use_move(move_index: int) -> Array[String]:
	var lines: Array[String] = []
	if phase != Phase.PLAYER_INPUT:
		return lines
	var player_move: MoveData = get_active_moves()[move_index]
	var wild_move: MoveData = _pick_wild_move()
	if active.get_speed() >= wild.get_speed():
		_attack(active, wild, player_move, lines)
		if not wild.is_fainted():
			_attack(wild, active, wild_move, lines)
	else:
		_attack(wild, active, wild_move, lines)
		if not active.is_fainted():
			_attack(active, wild, player_move, lines)
	_resolve_round(lines)
	return lines


func player_switch(party_index: int) -> Array[String]:
	var lines: Array[String] = []
	if phase != Phase.PLAYER_INPUT and phase != Phase.FORCED_SWITCH:
		return lines
	var target: CreatureInstance = party[party_index]
	if target.is_fainted() or target == active:
		return lines
	var was_forced: bool = phase == Phase.FORCED_SWITCH
	active = target
	_add_participant(active)
	lines.append("Go, %s!" % active.get_display_name())
	if was_forced:
		phase = Phase.PLAYER_INPUT
	else:
		_attack(wild, active, _pick_wild_move(), lines)
		_resolve_round(lines)
	return lines


## Throws one orb of `item_id` from the inventory. With none owned, returns one line and the
## turn is not used.
func player_throw_orb(item_id: StringName = DEFAULT_ORB) -> Array[String]:
	var lines: Array[String] = []
	if phase != Phase.PLAYER_INPUT:
		return lines
	var orb := CreatureDB.get_item(item_id)
	if orb == null or orb.kind != ItemData.Kind.ORB:
		lines.append("That is not an orb!")
		return lines
	if not GameManager.use_item(item_id):
		lines.append("You have no %ss! Buy orbs from the merchant in town." % orb.display_name)
		return lines
	lines.append("You hurl a %s at %s!" % [orb.display_name, wild.get_display_name()])
	if randf() < catch_chance(orb.power):
		var was_owned: bool = GameManager.has_species(wild.data.id)
		caught_instance = GameManager.add_creature(wild.data, wild.level)
		phase = Phase.CAUGHT
		lines.append("Gotcha! %s was captured!" % wild.data.display_name)
		if was_owned:
			lines.append("Already owned - it empowers your %s (+5%% stats)." % wild.data.display_name)
		_award_xp(Leveling.CAPTURE_SHARE, lines)
	else:
		lines.append("%s broke free!" % wild.get_display_name())
		_attack(wild, active, _pick_wild_move(), lines)
		_resolve_round(lines)
	return lines


## Uses a heal/revive item on party member `party_index`. If it can't help that creature,
## returns one line and the turn is not used; otherwise the wild creature attacks.
func player_use_item(item_id: StringName, party_index: int) -> Array[String]:
	var lines: Array[String] = []
	if phase != Phase.PLAYER_INPUT or party_index < 0 or party_index >= party.size():
		return lines
	var item := CreatureDB.get_item(item_id)
	var target: CreatureInstance = party[party_index]
	if item == null or GameManager.get_item_count(item_id) <= 0:
		lines.append("You don't have that item.")
		return lines
	var result: String = GameManager.apply_item(item_id, target)
	if result.is_empty():
		lines.append("%s won't have any effect on %s." % [item.display_name, target.get_display_name()])
		return lines
	lines.append(result)
	_attack(wild, active, _pick_wild_move(), lines)
	_resolve_round(lines)
	return lines


func player_flee() -> Array[String]:
	var lines: Array[String] = []
	if phase != Phase.PLAYER_INPUT:
		return lines
	var chance: float = clampf(0.5 + 0.02 * float(active.get_speed() - wild.get_speed()), 0.2, 0.95)
	if randf() < chance:
		phase = Phase.FLED
		lines.append("You got away safely!")
	else:
		lines.append("Couldn't escape!")
		_attack(wild, active, _pick_wild_move(), lines)
		_resolve_round(lines)
	return lines


# --- Internals --------------------------------------------------------------

static func calc_damage(attacker: CreatureInstance, defender: CreatureInstance, move: MoveData) -> int:
	var level_term: float = (2.0 * float(attacker.level)) / 5.0 + 2.0
	var ratio: float = float(attacker.get_attack()) / float(maxi(1, defender.get_defense()))
	var base: float = (level_term * float(move.power) * ratio) / 50.0 + 2.0
	var mult: float = CreatureData.effectiveness(move.element, defender.data.element)
	if move.element == attacker.data.element:
		mult *= 1.2  # same-element bonus
	mult *= randf_range(0.85, 1.0)
	return maxi(1, int(base * mult))


func _attack(attacker: CreatureInstance, defender: CreatureInstance, move: MoveData, lines: Array[String]) -> void:
	lines.append("%s used %s!" % [attacker.get_display_name(), move.display_name])
	if randf() > move.accuracy:
		lines.append("It missed!")
		return
	var eff: float = CreatureData.effectiveness(move.element, defender.data.element)
	var dmg: int = calc_damage(attacker, defender, move)
	defender.take_damage(dmg)
	if eff > 1.0:
		lines.append("It's super effective!")
	elif eff < 1.0:
		lines.append("It's not very effective...")
	lines.append("%s took %d damage." % [defender.get_display_name(), dmg])
	if defender.is_fainted():
		lines.append("%s fainted!" % defender.get_display_name())


func _resolve_round(lines: Array[String]) -> void:
	if wild.is_fainted():
		phase = Phase.WON
		token_reward = Economy.win_reward(wild)
		GameManager.add_tokens(token_reward)
		lines.append("Victory! You earned %d tokens." % token_reward)
		_award_xp(1.0, lines)
	elif active.is_fainted():
		if _first_alive() == null:
			phase = Phase.LOST
			lines.append("Your whole team has fainted...")
		else:
			phase = Phase.FORCED_SWITCH
			lines.append("Choose your next creature!")
	else:
		phase = Phase.PLAYER_INPUT


func _add_participant(inst: CreatureInstance) -> void:
	if inst != null and not participants.has(inst):
		participants.append(inst)


## One reward roll per battle, scaled by `share`, given in full to every participant.
func _award_xp(share: float, lines: Array[String]) -> void:
	xp_awarded = maxi(1, roundi(float(Leveling.xp_reward(wild)) * share))
	for inst: CreatureInstance in participants:
		if inst.level >= Leveling.MAX_LEVEL:
			continue
		var old_level: int = inst.level
		lines.append("%s gained %d XP!" % [inst.get_display_name(), xp_awarded])
		if inst.add_xp(xp_awarded) > 0:
			lines.append("%s grew to Lv %d!" % [inst.get_display_name(), inst.level])
			level_ups.append({"name": inst.get_display_name(), "old_level": old_level, "new_level": inst.level})


func _first_alive() -> CreatureInstance:
	for inst: CreatureInstance in party:
		if not inst.is_fainted():
			return inst
	return null


func _moves_of(creature: CreatureInstance) -> Array[MoveData]:
	var out: Array[MoveData] = []
	for id: String in creature.data.move_ids:
		var move := CreatureDB.get_move(StringName(id))
		if move != null:
			out.append(move)
	if out.is_empty():
		out.append(CreatureDB.get_move(&"tackle"))
	return out


func _pick_wild_move() -> MoveData:
	var moves := _moves_of(wild)
	return moves[randi() % moves.size()]
