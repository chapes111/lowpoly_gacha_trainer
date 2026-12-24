class_name CombatConfig
extends RefCounted
## Every world-combat tuning number in one place (slice 1: one controlled creature vs wild mobs).
## Damage tuning (1,500 simulated fights, starter vs each Goldmeadow species, abilities used on cooldown):
## same-level median time-to-kill about 16.6 s (p10 12, p90 20), damage taken about 21% of max HP per 10 s.

## Combat works in tenths of an HP so small real-time hits still register. A creature's combat HP is
## current_hp * HP_SCALE; every change writes ceil(hp / HP_SCALE) back to CreatureInstance.current_hp.
const HP_SCALE: float = 10.0
## Per-side multipliers on BattleState.calc_damage() for real time.
const PLAYER_DAMAGE_SCALE: float = 0.22
const MOB_DAMAGE_SCALE: float = 0.13
## While the onboarding tutorial is active, mobs hit softer.
const TUTORIAL_MOB_DAMAGE: float = 0.7

## XP falloff by level difference (WoW style), for every kill or catch: full XP while the wild creature is at most
## XP_FULL_DIFF levels under the creature earning it, then less per level, down to XP_FLOOR_SHARE from XP_FLOOR_DIFF
## levels under and lower. Higher-level creatures give full XP (no bonus).
const XP_FULL_DIFF: int = -2
const XP_FLOOR_DIFF: int = -5
const XP_FLOOR_SHARE: float = 0.1


## Share of a kill's XP for a creature of `earner_level` beating one of `wild_level` (1.0 down to XP_FLOOR_SHARE).
static func xp_level_share(wild_level: int, earner_level: int) -> float:
	var diff: int = wild_level - earner_level
	if diff >= XP_FULL_DIFF:
		return 1.0
	if diff <= XP_FLOOR_DIFF:
		return XP_FLOOR_SHARE
	var t: float = float(XP_FULL_DIFF - diff) / float(XP_FULL_DIFF - XP_FLOOR_DIFF)
	return lerpf(1.0, XP_FLOOR_SHARE, t)


const CRIT_CHANCE: float = 0.05
const CRIT_MULT: float = 1.5

## Auto-attack: a virtual Normal move on a fixed swing timer while the target is in range.
const AUTO_POWER: int = 30
const SWING_TIME: float = 2.0
const GCD: float = 1.5

## Ability derivation from MoveData.power (when the move's own field is -1).
const NO_COOLDOWN_MAX_POWER: int = 40
const CAST_SHORT_MIN_POWER: int = 61
const CAST_SHORT: float = 1.5
const CAST_LONG_MIN_POWER: int = 81
const CAST_LONG: float = 2.5
const FOCUS_PER_POWER: float = 0.25

const FOCUS_MAX: float = 100.0
const FOCUS_REGEN_OUT: float = 10.0
const FOCUS_REGEN_IN: float = 5.0

## Out-of-combat HP regen: fraction of max HP per second, after a delay.
const HP_REGEN_PER_SEC: float = 0.02
const HP_REGEN_DELAY: float = 5.0

## Wild mobs.
const MOB_ABILITY_INTERVAL: float = 5.0
## Every wild mob fights in melee, whatever its species' reach is when owned.
const MOB_ATTACK_RANGE: float = 3.5
## Seconds after loading a save in which nearby mobs don't aggro on their own (attacking them still starts a fight).
const LOAD_GRACE: float = 3.0
const AGGRO_RADIUS: float = 8.0
const LEASH_RADIUS: float = 30.0
const AI_TICK: float = 0.1
const MOB_WALK_SPEED: float = 2.0
const MOB_RUN_SPEED: float = 5.5
const MOB_EVADE_SPEED: float = 8.0
## Idle mobs farther from the player than this stand still and think once a second.
const MOB_SLEEP_DISTANCE: float = 60.0
const MOB_STUCK_SECONDS: float = 3.0
const MOB_CORPSE_SECONDS: float = 3.0
## Bodies in the mob pool: a safety stop, the densest area has about 45 mobs in reach.
const MAX_MOBS: int = 60
## Spawn camps fill within the first distance of the player and empty beyond the second.
const CAMP_WAKE_RADIUS: float = 110.0
const CAMP_SLEEP_RADIUS: float = 150.0
## Fighting mobs drift apart when closer than this (metres between centres), at most this fast (m/s).
const MOB_SEPARATION: float = 1.2
const MOB_SEPARATION_SPEED: float = 1.6
## Pushes weaker than this share are ignored, so a settled pack stands still.
const MOB_SEPARATION_DEADZONE: float = 0.12

## The active trio and threat. A mob changes target only when another creature's threat passes
## THREAT_SWITCH x its current target's. Healing makes HEAL_THREAT per HP, split over the engaged mobs.
## Creatures fighting at once in the open world: one, like WoW Classic. A dungeon would set
## WorldCombat.party_size to MAX_ACTIVE_CREATURES (companions, party frames, swapping mid-fight).
const ACTIVE_PARTY_SIZE: int = 1
const MAX_ACTIVE_CREATURES: int = 3
## With a locked team (a dungeon), a creature that fainted in a won fight gets up with this share of its HP.
const DUNGEON_REVIVE_HP: float = 0.25
const THREAT_SWITCH: float = 1.1
const HEAL_THREAT: float = 0.3
## Threat a mob starts with on whoever it turns on, so the first small heal doesn't steal it.
const AGGRO_THREAT: float = 30.0
## When a mob joins a fight, its pair partner joins too if this close, up to party size + 1 engaged mobs.
## Off during the tutorial.
const SOCIAL_AGGRO_RADIUS: float = 8.0
## Changing which creature you control: cooldown and camera blend.
const SWAP_COOLDOWN: float = 1.0
const SWAP_BLEND: float = 0.3
## Seconds between the ticks of a heal over time.
const HOT_TICK: float = 3.0

## Companion decisions (CompanionAI).
const TANK_GUARD_BELOW: float = 0.6
const HEAL_BELOW: float = 0.7
const RENEW_BELOW: float = 0.9
## A tank attacks only while this much Focus is left over, so Taunt or Guard is always affordable.
const TANK_FOCUS_RESERVE: float = 15.0
## A healer attacks only above this much Focus, so heals are never starved.
const HEALER_ATTACK_FOCUS: float = 50.0
## Alone it only keeps enough for one Heal.
const HEALER_SOLO_FOCUS: float = 20.0

## Possession and targeting.
const AVATAR_SPEED: float = 6.5
const FOLLOW_DISTANCE: float = 2.5
const CAMERA_BLEND: float = 0.4
const DISENGAGE_SECONDS: float = 5.0
const TARGET_RANGE: float = 40.0
## Half-angle of the Tab-targeting cone in front of the camera (120 degrees in total).
const TARGET_HALF_ANGLE_DEG: float = 60.0

## Orb throw (T).
const ORB_CAST: float = 2.5
const ORB_RANGE: float = 25.0


## Floating combat text pool.
const TEXT_POOL: int = 20
const TEXT_RISE: float = 1.2
const TEXT_SECONDS: float = 1.0


## Inside a safe zone of the current map (MapData.safe_zones; Route 1's is the village west of its gate): no aggro,
## no engaging; chasing mobs evade at its edge.
static func is_safe(pos: Vector3) -> bool:
	return MapManager.is_safe(pos)


## The attacker must face its target within this half-angle (degrees) to swing, start an ability or throw.
const FACING_HALF_ANGLE: float = 90.0
## The same HUD message shows at most once per this many seconds (a different one always shows).
const NOTICE_REPEAT: float = 0.4
## A wild mob's overhead HP bar shows within this distance of the trainer/creature (or when targeted,
## fighting or hurt).
const BAR_SHOW_DISTANCE: float = 25.0
## Its name shows within this distance.
const NAME_SHOW_DISTANCE: float = 45.0
## A mob is crowded with this many other living mobs within CROWD_RADIUS; it stays so until they are beyond
## CROWD_EXIT_RADIUS. In a crowd only the target and hurt mobs keep their names, and idle mobs show nothing.
const CROWD_OTHERS: int = 2
const CROWD_RADIUS: float = 6.0
const CROWD_EXIT_RADIUS: float = 7.0
