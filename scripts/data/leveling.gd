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
const QUEST_XP_KILLS: int = 1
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


## Same-level kills beyond the quests before a quest's level_min is flagged in the pacing report.
const PACING_GRIND_LIMIT: int = 15
## The creature a new player levels: the starter's level.
const PACING_START_LEVEL: int = 5


## The quests in the order a player would do them: each after its prerequisites, lowest level first.
static func quest_chain_order(quests: Array[QuestData]) -> Array[QuestData]:
	var left: Array[QuestData] = quests.duplicate()
	var done: Array[StringName] = []
	var out: Array[QuestData] = []
	while not left.is_empty():
		var ready: Array[QuestData] = left.filter(func(q: QuestData) -> bool:
			return q.prerequisites.all(func(p: StringName) -> bool: return done.has(p)))
		if ready.is_empty():
			break  # a cycle (the smoke test reports it)
		ready.sort_custom(func(a: QuestData, b: QuestData) -> bool:
			return a.level_min < b.level_min if a.level_min != b.level_min else a.recommended_level < b.recommended_level)
		out.append(ready[0])
		done.append(ready[0].id)
		left.erase(ready[0])
	return out


## Simulates one creature doing every quest in chain order, earning the average XP of the kills each quest takes (at
## the area's middle level, after the level falloff), its catches (CAPTURE_SHARE) and the quest XP. Before a quest whose level_min it hasn't
## reached, it fights same-level kills of a Common creature until it has. One entry per quest:
## {quest, level (at unlock), extra (kills needed), after (level after turn-in), flagged}.
static func quest_pacing() -> Array[Dictionary]:
	return _simulate(PACING_START_LEVEL, quest_chain_order(CreatureDB.get_quests()))


## A creature that walks through a gate the moment its unlock quest is done: it starts at the level the full chain
## reaches with that quest and does only the target map's quests, in chain order. Rows as quest_pacing().
static func arrival_pacing(gate: GateData) -> Array[Dictionary]:
	var start: int = PACING_START_LEVEL
	for row: Dictionary in quest_pacing():
		if (row["quest"] as QuestData).id == gate.unlock_quest:
			start = int(row["after"])
	var order: Array[QuestData] = []
	for quest: QuestData in quest_chain_order(CreatureDB.get_quests()):
		if quest.map_id == gate.target_map:
			order.append(quest)
	return _simulate(start, order)


static func _simulate(start_level: int, quests: Array[QuestData]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var level: int = start_level
	var xp: float = 0.0
	for quest: QuestData in quests:
		var at_unlock: int = level
		var extra: int = 0
		while level < quest.level_min and level < MAX_LEVEL:
			xp += REWARD_PER_LEVEL * level
			extra += 1
			while level < MAX_LEVEL and xp >= xp_to_next(level):
				xp -= xp_to_next(level)
				level += 1
		var gain: float = float(quest.reward_xp)
		for obj: ObjectiveData in quest.objectives:
			var data := CreatureDB.get_creature(obj.species) if obj.species != &"" else null
			if data == null:
				continue
			var area := CreatureDB.get_area(obj.area_id)
			var mob_level: float = (area.min_level + area.max_level) / 2.0 if area != null else float(quest.recommended_level)
			var per_kill: float = REWARD_PER_LEVEL * mob_level * float(TIER_MULT.get(data.tier, 1.0)) \
				* CombatConfig.xp_level_share(roundi(mob_level), level)
			match obj.type:
				ObjectiveData.Type.KILL:
					gain += per_kill * obj.count
				ObjectiveData.Type.COLLECT:
					gain += per_kill * obj.count / maxf(obj.drop_chance, 0.05)
				ObjectiveData.Type.CATCH:
					gain += per_kill * CAPTURE_SHARE * obj.count
		xp += gain
		while level < MAX_LEVEL and xp >= xp_to_next(level):
			xp -= xp_to_next(level)
			level += 1
		out.append({"quest": quest, "level": at_unlock, "extra": extra, "after": level, "flagged": extra > PACING_GRIND_LIMIT})
	return out


static func quest_pacing_report() -> String:
	var lines: Array[String] = [
		"QUEST PACING  (one creature from Lv %d doing every quest in chain order; extra = same-level kills needed first, flagged over %d)" % [PACING_START_LEVEL, PACING_GRIND_LIMIT],
		"#   Quest                      min  at unlock  extra  after",
	]
	var i: int = 0
	for row: Dictionary in quest_pacing():
		i += 1
		var quest: QuestData = row["quest"]
		lines.append("%-3d %-26s %3d %10d %6d %6d%s" % [i, String(quest.id).trim_prefix(String(quest.map_id) + ".").left(26),
			quest.level_min, int(row["level"]), int(row["extra"]), int(row["after"]), "   <-- FLAG" if bool(row["flagged"]) else ""])
	# Every gate that opens with a quest: a creature going straight through at the level that quest leaves it.
	for map: MapData in CreatureDB.get_maps():
		for gate: GateData in map.gates:
			var target := CreatureDB.get_map(gate.target_map)
			if gate.unlock_quest == &"" or target == null:
				continue
			var rows := arrival_pacing(gate)
			var start: int = int(rows[0]["level"]) if not rows.is_empty() else PACING_START_LEVEL
			var unlock := CreatureDB.get_quest(gate.unlock_quest)
			lines.append("")
			lines.append("ARRIVING IN %s right after \"%s\" (Lv %d): only %s's quests; its camps are %s" % [target.display_name,
				unlock.title if unlock != null else String(gate.unlock_quest), start, target.display_name, target.level_band()])
			lines.append("#   Quest                      min  at unlock  extra  after")
			var k: int = 0
			for row: Dictionary in rows:
				k += 1
				var q: QuestData = row["quest"]
				lines.append("%-3d %-26s %3d %10d %6d %6d%s" % [k, String(q.id).trim_prefix(String(q.map_id) + ".").left(26),
					q.level_min, int(row["level"]), int(row["extra"]), int(row["after"]), "   <-- FLAG" if bool(row["flagged"]) else ""])
	return "\n".join(lines)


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
