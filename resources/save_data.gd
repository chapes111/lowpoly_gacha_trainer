class_name SaveData
extends Resource
## Everything that persists between sessions. Saved/loaded as a .tres by GameManager.

const SAVE_PATH: String = "user://savegame.tres"
const CURRENT_VERSION: int = 1

@export var version: int = CURRENT_VERSION
@export var tokens: int = 0
## Pulls since the last Legendary. Hard pity triggers when this reaches PITY_LIMIT - 1.
@export var pity_counter: int = 0
@export var total_pulls: int = 0
## Index 0..5 is the active battle party; everything after sits in storage.
@export var roster: Array[CreatureInstance] = []
## Item id (String) -> count. Old saves without this field load empty.
@export var inventory: Dictionary = {}
## Wild zone ids already visited (first-visit token bonus is paid once per zone).
@export var visited_zones: Array[String] = []

## Onboarding. Old saves without these fields load as "tutorial finished, no hints", so they play as before.
const TUTORIAL_DONE: int = 100
## 0..TutorialSteps.LAST_STEP = active goal; TUTORIAL_DONE = finished or skipped.
@export var tutorial_step: int = TUTORIAL_DONE
## Tip id (String) -> true once shown.
@export var tips_seen: Dictionary = {}
## One-time hints are only shown for games started (or tutorials replayed) with onboarding.
@export var tips_enabled: bool = false
## The completion reward is paid once per save, however often the tutorial is replayed.
@export var tutorial_reward_paid: bool = false
## The step-2 token top-up (replay safety net) is granted once per save.
@export var tutorial_grant_paid: bool = false
## Quests taken and not yet turned in: quest id (String) -> {"progress": Array[int] per objective, "tracked": bool}.
@export var quests: Dictionary = {}
## Quest ids turned in (each pays once).
@export var completed_quests: Array[String] = []
## The quest the gold beam points at ("" = none).
@export var focused_quest: String = ""
## Map points of interest found (MapPoi ids such as "route1.hub_millbrook_mill"). The village is always known.
@export var discovered_pois: Array[String] = []
## Where the trainer stands: the map, the last position and facing out of combat on it (MapManager.write_position;
## a save never stores a spot in the middle of a fight). Old saves load with has_map_position false: Route 1's spawn.
@export var current_map: String = "route1"
@export var map_position: Vector3 = Vector3.ZERO
@export var map_yaw: float = 0.0
@export var has_map_position: bool = false
