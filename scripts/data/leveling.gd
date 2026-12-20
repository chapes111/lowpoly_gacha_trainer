class_name Leveling
extends RefCounted
## XP curve and battle rewards. Every tuning number lives here; CreatureInstance.add_xp applies them.
##
## Curve: XP needed from level L to L+1 = round(CURVE_BASE * L^CURVE_EXP). A Lv5 Common needs about
## 5 wins in Goldmeadow Grass (Lv 3-7) to reach Lv6; later levels get steadily steeper.
## Reward per win: REWARD_PER_LEVEL * wild level * tier multiplier, +/- REWARD_VARIANCE.

const MAX_LEVEL: int = 50
const CURVE_BASE: float = 4.7
const CURVE_EXP: float = 1.8
const REWARD_PER_LEVEL: float = 3.5
const REWARD_VARIANCE: float = 0.1
## Share of the reward for a capture (fleeing or losing gives nothing).
const CAPTURE_SHARE: float = 0.5
## Quest XP = this many same-level kills of the quest's species (Economy.quest_tier), at its recommended level.
const QUEST_XP_KILLS: int = 5
const TIER_MULT: Dictionary = {
	CreatureData.Tier.COMMON: 1.0,
	CreatureData.Tier.RARE: 1.5,
	CreatureData.Tier.EPIC: 2.2,
	CreatureData.Tier.LEGENDARY: 3.0,
}


## XP needed to go from `level` to `level + 1`. 0 at MAX_LEVEL (nothing left to earn).
static func xp_to_next(level: int) -> int:
	if level >= MAX_LEVEL:
		return 0
	return maxi(1, roundi(CURVE_BASE * pow(float(maxi(level, 1)), CURVE_EXP)))


## Reward before variance: the average XP for beating `wild`.
static func base_reward(wild: CreatureInstance) -> float:
	return REWARD_PER_LEVEL * float(wild.level) * float(TIER_MULT.get(wild.data.tier, 1.0))


## XP for beating `wild`, with +/- REWARD_VARIANCE randomness. At least 1.
static func xp_reward(wild: CreatureInstance) -> int:
	var variance: float = randf_range(1.0 - REWARD_VARIANCE, 1.0 + REWARD_VARIANCE)
	return maxi(1, roundi(base_reward(wild) * variance))


## The XP reward the formula gives `quest` (tools/generate_quests.py writes the same number).
static func quest_xp(quest: QuestData) -> int:
	return roundi(float(QUEST_XP_KILLS) * REWARD_PER_LEVEL * float(quest.recommended_level) * float(TIER_MULT.get(Economy.quest_tier(quest), 1.0)))


## Human-readable tuning report: the curve for levels 1-50 and average wins per level in each wild zone
## (from resources/zones/*.tres). Printed by the F1 debug panel.
static func curve_report() -> String:
	var zones := CreatureDB.get_zones()
	var avg: Array[float] = []
	var avg_text: Array[String] = []
	var header: String = "Lv  to_next  total_to_reach"
	for zone: WildZoneData in zones:
		avg.append(average_zone_reward(zone))
		avg_text.append("%s %.1f XP" % [zone.display_name, avg[-1]])
		header += "  %14s" % ("wins@" + String(zone.id).left(9))
	var lines: Array[String] = [
		"XP curve (CURVE_BASE %.2f, CURVE_EXP %.2f, REWARD_PER_LEVEL %.2f)" % [CURVE_BASE, CURVE_EXP, REWARD_PER_LEVEL],
		"Average win: " + ", ".join(avg_text),
		header,
	]
	var total: int = 0
	for level: int in range(1, MAX_LEVEL + 1):
		var need: int = xp_to_next(level)
		var line: String = "%2d  %7d  %14d" % [level, need, total]
		for a: float in avg:
			line += "  %14s" % ("%.1f" % (float(need) / a) if need > 0 and a > 0.0 else "-")
		lines.append(line)
		total += need
	return "\n".join(lines)


## Average XP for one win in `zone`: weight-averaged over its entries, using each entry's mid level.
static func average_zone_reward(zone: WildZoneData) -> float:
	var weight_sum: float = zone.total_weight()
	if weight_sum <= 0.0:
		return 0.0
	var sum: float = 0.0
	for entry: WildEntry in zone.entries:
		if entry.species == null or entry.weight <= 0.0:
			continue
		var mid: float = float(entry.min_level + entry.max_level) / 2.0
		sum += entry.weight * REWARD_PER_LEVEL * mid * float(TIER_MULT.get(entry.species.tier, 1.0))
	return sum / weight_sum
