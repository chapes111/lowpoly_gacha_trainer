class_name BattleRewards
extends RefCounted
## What a won or captured fight pays out, shared by the turn-based battle (BattleState) and world combat.
## Tokens come from Economy.win_reward, XP from Leveling (every participant gets the full roll on a win,
## Leveling.CAPTURE_SHARE of it on a capture), each scaled by CombatConfig.xp_level_share for its own level. Each call appends the battle-log lines it produced.


class Result extends RefCounted:
	var tokens: int = 0
	## XP of the roll before the level falloff (what a participant within CombatConfig.XP_FULL_DIFF levels gets).
	var xp: int = 0
	## XP each participant actually received, in participant order (0 for one at the level cap).
	var xp_each: Array[int] = []
	## One entry per creature that levelled: {"name": String, "old_level": int, "new_level": int}.
	var level_ups: Array[Dictionary] = []
	## The roster creature a capture added or empowered (null on a win).
	var caught: CreatureInstance = null
	## The level a capture raised an already owned creature to (0 = no raise).
	var raised_to: int = 0


## `wild` fainted: pays tokens and the full XP roll to every participant.
static func win(wild: CreatureInstance, participants: Array[CreatureInstance], lines: Array[String]) -> Result:
	var result := Result.new()
	result.tokens = Economy.win_reward(wild)
	GameManager.add_tokens(result.tokens)
	lines.append("Victory! You earned %d tokens." % result.tokens)
	award_xp(wild, participants, 1.0, lines, result)
	return result


## `wild` was caught: it joins the roster (a duplicate species empowers the owned one, and raises it to the
## wild one's level when that is higher) and every participant gets Leveling.CAPTURE_SHARE of the XP roll.
static func capture(wild: CreatureInstance, participants: Array[CreatureInstance], lines: Array[String]) -> Result:
	var result := Result.new()
	var was_owned: bool = GameManager.has_species(wild.data.id)
	result.caught = GameManager.add_creature(wild.data, wild.level)
	lines.append("Gotcha! %s was captured!" % wild.data.display_name)
	if was_owned:
		lines.append("Already owned - it empowers your %s (+5%% stats)." % wild.data.display_name)
		_raise_to(result, wild.level, lines)
	award_xp(wild, participants, Leveling.CAPTURE_SHARE, lines, result)
	return result


## Raises the owned creature a capture empowered to `level`, if that is higher. As on a level-up, current HP
## rises by the max-HP gain and a fainted creature stays fainted; XP toward the next level is kept.
static func _raise_to(result: Result, level: int, lines: Array[String]) -> void:
	var inst: CreatureInstance = result.caught
	var old_level: int = inst.level
	var new_level: int = mini(level, Leveling.MAX_LEVEL)
	if new_level <= old_level:
		return
	var old_max: int = inst.get_max_hp()
	inst.level = new_level
	if not inst.is_fainted():
		inst.current_hp += inst.get_max_hp() - old_max
	if new_level >= Leveling.MAX_LEVEL:
		inst.xp = 0
	result.raised_to = new_level
	result.level_ups.append({"name": inst.get_display_name(), "old_level": old_level, "new_level": new_level})
	lines.append("Your %s is now Lv %d, like the one you caught!" % [inst.get_display_name(), new_level])
	GameManager.roster_changed.emit()


## One XP roll for `wild`, scaled by `share`, given to every participant below the level cap, each scaled by the
## level falloff (CombatConfig.xp_level_share).
static func award_xp(wild: CreatureInstance, participants: Array[CreatureInstance], share: float,
		lines: Array[String], result: Result) -> void:
	var roll: float = float(Leveling.xp_reward(wild)) * share
	result.xp = maxi(1, roundi(roll))
	for inst: CreatureInstance in participants:
		if inst.level >= Leveling.MAX_LEVEL:
			result.xp_each.append(0)
			continue
		var gained: int = maxi(1, roundi(roll * CombatConfig.xp_level_share(wild.level, inst.level)))
		result.xp_each.append(gained)
		var old_level: int = inst.level
		lines.append("%s gained %d XP!" % [inst.get_display_name(), gained])
		if inst.add_xp(gained) > 0:
			lines.append("%s grew to Lv %d!" % [inst.get_display_name(), inst.level])
			result.level_ups.append({"name": inst.get_display_name(), "old_level": old_level, "new_level": inst.level})
