class_name GachaSystem
extends RefCounted
## Gacha rules + the pull operation. Reads/writes tokens, pity and roster through GameManager.
##
## Pity: GameManager.pity_counter counts pulls since the last Legendary.
## When counter + 1 >= PITY_LIMIT the pull is a guaranteed Legendary (pull #50 at the latest).

## Tokens per summon (tuned in Economy).
const PULL_COST: int = Economy.PULL_COST
const PITY_LIMIT: int = 50

const TIER_ORDER: Array[CreatureData.Tier] = [
	CreatureData.Tier.COMMON,
	CreatureData.Tier.RARE,
	CreatureData.Tier.EPIC,
	CreatureData.Tier.LEGENDARY,
]

## Percent chance per tier (must sum to 100).
const TIER_RATES: Dictionary = {
	CreatureData.Tier.COMMON: 60.0,
	CreatureData.Tier.RARE: 28.0,
	CreatureData.Tier.EPIC: 9.0,
	CreatureData.Tier.LEGENDARY: 3.0,
}

## Level a freshly summoned creature starts at.
const TIER_START_LEVEL: Dictionary = {
	CreatureData.Tier.COMMON: 5,
	CreatureData.Tier.RARE: 10,
	CreatureData.Tier.EPIC: 15,
	CreatureData.Tier.LEGENDARY: 20,
}


class PullResult extends RefCounted:
	var data: CreatureData
	var instance: CreatureInstance
	var is_new: bool = true
	var was_pity: bool = false


## Spends PULL_COST tokens and summons one creature. Returns null if the player can't pay.
static func pull_once() -> PullResult:
	if not GameManager.spend_tokens(PULL_COST):
		return null

	var pity_before: int = GameManager.get_pity()
	var force_legendary: bool = pity_before + 1 >= PITY_LIMIT
	var tier: CreatureData.Tier = _roll_tier(force_legendary)
	var data: CreatureData = _pick_creature(tier)

	var result := PullResult.new()
	result.data = data
	result.was_pity = force_legendary
	result.is_new = not GameManager.has_species(data.id)
	var level: int = TIER_START_LEVEL[data.tier]
	result.instance = GameManager.add_creature(data, level)

	if data.tier == CreatureData.Tier.LEGENDARY:
		GameManager.set_pity(0)
	else:
		GameManager.set_pity(pity_before + 1)
	GameManager.register_pull()
	return result


static func pulls_until_guarantee() -> int:
	return maxi(1, PITY_LIMIT - GameManager.get_pity())


static func rates_text() -> String:
	var parts: Array[String] = []
	for tier: CreatureData.Tier in TIER_ORDER:
		parts.append("%s %.0f%%" % [CreatureData.tier_name(tier), TIER_RATES[tier]])
	return "  |  ".join(parts)


static func _roll_tier(force_legendary: bool) -> CreatureData.Tier:
	if force_legendary:
		return CreatureData.Tier.LEGENDARY
	var roll: float = randf() * 100.0
	var running: float = 0.0
	for tier: CreatureData.Tier in TIER_ORDER:
		running += float(TIER_RATES[tier])
		if roll < running:
			return tier
	return CreatureData.Tier.COMMON


## Random creature of the tier; falls back to lower tiers if a pool is empty.
static func _pick_creature(tier: CreatureData.Tier) -> CreatureData:
	var t: int = tier
	while t >= 0:
		var pool := CreatureDB.get_gacha_pool(t as CreatureData.Tier)
		if not pool.is_empty():
			return pool[randi() % pool.size()]
		t -= 1
	push_error("GachaSystem: no creatures in any gacha pool!")
	return null
