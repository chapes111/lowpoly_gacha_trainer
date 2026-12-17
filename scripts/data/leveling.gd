class_name Leveling
extends RefCounted
## XP curve and battle rewards. Every tuning number lives here; CreatureInstance.add_xp applies them.
##
## Curve: XP needed from level L to L+1 = round(CURVE_BASE * L^CURVE_EXP). A Lv5 Common needs about
## 4 wins in the Lv 3-8 grass to reach Lv6; later levels get steadily steeper.
## Reward per win: REWARD_PER_LEVEL * wild level * tier multiplier, +/- REWARD_VARIANCE.

const MAX_LEVEL: int = 50
const CURVE_BASE: float = 4.7
const CURVE_EXP: float = 1.8
const REWARD_PER_LEVEL: float = 3.5
const REWARD_VARIANCE: float = 0.1
## Share of the reward for a capture (fleeing or losing gives nothing).
const CAPTURE_SHARE: float = 0.5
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


## Human-readable tuning report: the curve for levels 1-50 and average wins per level for a Lv5 Common
## in each tall-grass level band, using the live wild pool weights. Printed by the F1 debug panel.
static func curve_report() -> String:
	var bands: Array[Vector2i] = [Vector2i(3, 8), Vector2i(7, 12)]
	var avg: Array[float] = []
	for band: Vector2i in bands:
		avg.append(_average_wild_reward(band.x, band.y))
	var lines: Array[String] = [
		"XP curve (CURVE_BASE %.2f, CURVE_EXP %.2f, REWARD_PER_LEVEL %.2f)" % [CURVE_BASE, CURVE_EXP, REWARD_PER_LEVEL],
		"Average win: %.1f XP in Lv3-8 grass, %.1f XP in Lv7-12 grass" % [avg[0], avg[1]],
		"Lv  to_next  total_to_reach  wins@3-8  wins@7-12",
	]
	var total: int = 0
	for level: int in range(1, MAX_LEVEL + 1):
		var need: int = xp_to_next(level)
		var wins_a: String = "%9.1f" % (float(need) / avg[0]) if need > 0 and avg[0] > 0.0 else "        -"
		var wins_b: String = "%10.1f" % (float(need) / avg[1]) if need > 0 and avg[1] > 0.0 else "         -"
		lines.append("%2d  %7d  %14d %s %s" % [level, need, total, wins_a, wins_b])
		total += need
	return "\n".join(lines)


static func _average_wild_reward(min_level: int, max_level: int) -> float:
	var pool := CreatureDB.get_wild_pool()
	var weight_sum: float = 0.0
	var mult_sum: float = 0.0
	for data: CreatureData in pool:
		weight_sum += data.wild_weight
		mult_sum += data.wild_weight * float(TIER_MULT.get(data.tier, 1.0))
	if weight_sum <= 0.0:
		return 0.0
	var avg_level: float = float(min_level + max_level) / 2.0
	return REWARD_PER_LEVEL * avg_level * (mult_sum / weight_sum)
