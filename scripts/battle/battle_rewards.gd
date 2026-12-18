class_name BattleRewards
extends RefCounted
## What a won or captured fight pays out, shared by the turn-based battle (BattleState) and world combat.
## Tokens come from Economy.win_reward, XP from Leveling (every participant gets the full roll on a win,
## Leveling.CAPTURE_SHARE of it on a capture). Each call appends the battle-log lines it produced.


class Result extends RefCounted:
	var tokens: int = 0
	## XP each participant received.
	var xp: int = 0
	## One entry per creature that levelled: {"name": String, "old_level": int, "new_level": int}.
	var level_ups: Array[Dictionary] = []
	## The roster creature a capture added or empowered (null on a win).
	var caught: CreatureInstance = null


## `wild` fainted: pays tokens and the full XP roll to every participant.
static func win(wild: CreatureInstance, participants: Array[CreatureInstance], lines: Array[String]) -> Result:
	var result := Result.new()
	result.tokens = Economy.win_reward(wild)
	GameManager.add_tokens(result.tokens)
	lines.append("Victory! You earned %d tokens." % result.tokens)
	award_xp(wild, participants, 1.0, lines, result)
	return result


## `wild` was caught: it joins the roster (a duplicate species empowers the owned one) and every
## participant gets Leveling.CAPTURE_SHARE of the XP roll.
static func capture(wild: CreatureInstance, participants: Array[CreatureInstance], lines: Array[String]) -> Result:
	var result := Result.new()
	var was_owned: bool = GameManager.has_species(wild.data.id)
	result.caught = GameManager.add_creature(wild.data, wild.level)
	lines.append("Gotcha! %s was captured!" % wild.data.display_name)
	if was_owned:
		lines.append("Already owned - it empowers your %s (+5%% stats)." % wild.data.display_name)
	award_xp(wild, participants, Leveling.CAPTURE_SHARE, lines, result)
	return result


## One XP roll for `wild`, scaled by `share`, given in full to every participant below the level cap.
static func award_xp(wild: CreatureInstance, participants: Array[CreatureInstance], share: float,
		lines: Array[String], result: Result) -> void:
	result.xp = maxi(1, roundi(float(Leveling.xp_reward(wild)) * share))
	for inst: CreatureInstance in participants:
		if inst.level >= Leveling.MAX_LEVEL:
			continue
		var old_level: int = inst.level
		lines.append("%s gained %d XP!" % [inst.get_display_name(), result.xp])
		if inst.add_xp(result.xp) > 0:
			lines.append("%s grew to Lv %d!" % [inst.get_display_name(), inst.level])
			result.level_ups.append({"name": inst.get_display_name(), "old_level": old_level, "new_level": inst.level})
