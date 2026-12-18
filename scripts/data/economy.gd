class_name Economy
extends RefCounted
## Every token number in one place: pull cost, starting kit, battle rewards, first-visit bonuses,
## selling, whiteout penalty. Item prices live in resources/items/*.tres. Slots tune themselves
## in SlotMachineLogic (RTP about 93%) and are not changed here.
##
## Target: a casual player affords about 1 summon every 3-5 wild battles (see report()).

const PULL_COST: int = 50
const STARTING_TOKENS: int = 250
## Granted by GameManager.new_game() only (never to loaded saves).
const STARTER_KIT: Dictionary = {"basic_orb": 5, "potion": 2}
const WHITEOUT_PENALTY: int = 20
const SELL_RATE: float = 0.5
## Paid once per save when the onboarding tutorial is completed (not when skipped).
const TUTORIAL_REWARD: int = 50

## Win reward = round((WIN_BASE + WIN_PER_LEVEL * wild level) * tier multiplier) + randi(0..WIN_VARIANCE).
const WIN_BASE: float = 8.0
const WIN_PER_LEVEL: float = 1.25
const WIN_VARIANCE: int = 4
const WIN_TIER_MULT: Dictionary = {
	CreatureData.Tier.COMMON: 1.0,
	CreatureData.Tier.RARE: 1.25,
	CreatureData.Tier.EPIC: 1.6,
	CreatureData.Tier.LEGENDARY: 2.0,
}

## One-time tokens for the first visit to each wild zone (stored in SaveData.visited_zones).
const FIRST_VISIT_BONUS: Dictionary = {
	&"goldmeadow_grass": 25,
	&"whisperwood": 50,
	&"thornreach": 100,
}

## Report assumptions: battles per minute, and what a casual player uses up per battle in each zone.
const REPORT_BATTLES_PER_MINUTE: float = 1.0
const CASUAL_SPEND_PER_BATTLE: Dictionary = {
	&"goldmeadow_grass": {"potion": 0.25, "basic_orb": 0.25},
	&"whisperwood": {"super_potion": 0.25, "great_orb": 0.25},
	&"thornreach": {"super_potion": 1.0 / 3.0, "ultra_orb": 0.25},
}


static func sell_price(item: ItemData) -> int:
	return floori(float(item.price) * SELL_RATE)


static func base_win_reward(tier: CreatureData.Tier, level: int) -> float:
	return (WIN_BASE + WIN_PER_LEVEL * float(level)) * float(WIN_TIER_MULT.get(tier, 1.0))


## Tokens for beating `wild`.
static func win_reward(wild: CreatureInstance) -> int:
	return roundi(base_win_reward(wild.data.tier, wild.level)) + randi_range(0, WIN_VARIANCE)


static func first_visit_bonus(zone_id: StringName) -> int:
	return int(FIRST_VISIT_BONUS.get(zone_id, 0))


## Average tokens for one win in `zone` (weight-averaged over its entries at their mid level).
static func average_win(zone: WildZoneData) -> float:
	var total: float = zone.total_weight()
	if total <= 0.0:
		return 0.0
	var sum: float = 0.0
	for entry: WildEntry in zone.entries:
		var mid: float = float(entry.min_level + entry.max_level) / 2.0
		sum += entry.weight * (float(roundi(base_win_reward(entry.species.tier, roundi(mid)))) + float(WIN_VARIANCE) / 2.0)
	return sum / total


## Tokens a casual player spends on items per battle in `zone` (CASUAL_SPEND_PER_BATTLE).
static func average_spend(zone: WildZoneData) -> float:
	var spend: float = 0.0
	var plan: Dictionary = CASUAL_SPEND_PER_BATTLE.get(zone.id, {})
	for item_id: String in plan:
		var item := CreatureDB.get_item(StringName(item_id))
		if item != null:
			spend += float(item.price) * float(plan[item_id])
	return spend


static func battles_per_pull(zone: WildZoneData) -> float:
	var net: float = average_win(zone) - average_spend(zone)
	return float(PULL_COST) / net if net > 0.0 else INF


## Tuning report, printed from the F1 panel.
static func report() -> String:
	var lines: Array[String] = [
		"ECONOMY REPORT  (pull %d, x10 %d, start %d tokens, whiteout -%d)" % [PULL_COST, PULL_COST * 10, STARTING_TOKENS, WHITEOUT_PENALTY],
		"Assumes %.1f battle(s)/min, every battle won; casual item use per battle listed per zone." % REPORT_BATTLES_PER_MINUTE,
		"",
		"Zone                  avg win  spend  net   battles/pull  pulls/hour  first visit",
	]
	for zone: WildZoneData in CreatureDB.get_zones():
		var win: float = average_win(zone)
		var spend: float = average_spend(zone)
		var net: float = win - spend
		lines.append("%-20s %7.1f %6.1f %5.1f %13.1f %11.1f %12d" % [
			"%s (%s)" % [zone.display_name.left(11), zone.level_text()], win, spend, net,
			battles_per_pull(zone), 60.0 * REPORT_BATTLES_PER_MINUTE * net / float(PULL_COST), first_visit_bonus(zone.id)])
	lines.append("")
	lines.append("Tokens per wild win (before 0-%d bonus):  Lv   Common  Rare  Epic" % WIN_VARIANCE)
	for level: int in [3, 5, 8, 12, 16, 20]:
		lines.append("                                          %2d  %6d %5d %5d" % [level,
			roundi(base_win_reward(CreatureData.Tier.COMMON, level)),
			roundi(base_win_reward(CreatureData.Tier.RARE, level)),
			roundi(base_win_reward(CreatureData.Tier.EPIC, level))])
	lines.append("")
	lines.append("Catch chance and expected tokens per catch (orb price / chance):")
	var orbs: Array[ItemData] = []
	for item: ItemData in CreatureDB.get_items():
		if item.kind == ItemData.Kind.ORB:
			orbs.append(item)
	for target: Array in [["Common", 0.55], ["Rare", 0.35], ["Epic", 0.2]]:
		for hp_left: float in [0.5, 0.2]:
			var parts: Array[String] = []
			for orb: ItemData in orbs:
				var p: float = BattleState.catch_chance_for(float(target[1]), hp_left, orb.power)
				parts.append("%s %d%% (%dt)" % [orb.display_name, roundi(p * 100.0), roundi(float(orb.price) / p)])
			lines.append("  %-6s at %d%% HP: %s" % [target[0], roundi(hp_left * 100.0), "  ".join(parts)])
	return "\n".join(lines)
