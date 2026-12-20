class_name TutorialSteps
extends RefCounted
## Pure data and logic for the onboarding goals (no scene access, so the smoke test can drive it).
## Step i completes when one of STEPS[i].triggers arrives; any other event is ignored.
## After the last step the tutorial is finished (SaveData.TUTORIAL_DONE).

const DONE: int = SaveData.TUTORIAL_DONE

## Marker targets, resolved by Onboarding.
const TARGET_NONE: StringName = &""
const TARGET_SHRINE: StringName = &"shrine"
const TARGET_AREA: StringName = &"area"
const TARGET_MOB: StringName = &"mob"
const TARGET_MERCHANT: StringName = &"merchant"

## The area the tutorial sends the player to.
const AREA_ID: StringName = &"goldmeadow_grass"

## Tracker texts may use {pull_cost} and {tokens}.
const STEPS: Array[Dictionary] = [
	{
		"title": "Look around",
		"text": "Move with WASD. Hold right mouse (or click) to look around.",
		"triggers": [&"moved"],
		"target": TARGET_NONE,
	},
	{
		"title": "Visit the shrine",
		"text": "Follow the gold light to the summoning shrine and press E.",
		"triggers": [&"shrine_opened"],
		"target": TARGET_SHRINE,
	},
	{
		"title": "Summon once",
		"text": "Offer {pull_cost} tokens for Summon x1. You have {tokens}.",
		"triggers": [&"pull_done"],
		"target": TARGET_SHRINE,
	},
	{
		"title": "Head for Goldmeadow",
		"text": "Go east through the town gate, then north to the fields of Goldmeadow.",
		"triggers": [&"area_entered"],
		"target": TARGET_AREA,
	},
	{
		"title": "Win or catch",
		"text": "Tab targets a wild creature. Face it (hold right mouse to turn), use 1-6 for abilities and T to throw an orb. Win or catch one.",
		"triggers": [&"battle_won", &"creature_caught"],
		"target": TARGET_MOB,
	},
	{
		"title": "Visit the merchant",
		"text": "Back in town, the merchant by the fountain sells orbs and potions.",
		"triggers": [&"shop_opened"],
		"target": TARGET_MERCHANT,
	},
]

const LAST_STEP: int = 5


static func is_active(step: int) -> bool:
	return step >= 0 and step <= LAST_STEP


## A stored step that is neither an active goal nor DONE is corrupt: treat it as finished.
static func sanitize(step: int) -> int:
	return step if is_active(step) or step == DONE else DONE


## The step after `event_id` arrives at `step`: step + 1 (DONE after the last), or unchanged.
static func advance(step: int, event_id: StringName) -> int:
	if not is_active(step):
		return step
	if not (STEPS[step]["triggers"] as Array).has(event_id):
		return step
	return DONE if step == LAST_STEP else step + 1


static func title(step: int) -> String:
	return String(STEPS[step]["title"]) if is_active(step) else ""


static func text(step: int, tokens: int) -> String:
	if not is_active(step):
		return ""
	return String(STEPS[step]["text"]).format({"pull_cost": Economy.PULL_COST, "tokens": tokens})


static func target(step: int) -> StringName:
	return StringName(STEPS[step]["target"]) if is_active(step) else TARGET_NONE
