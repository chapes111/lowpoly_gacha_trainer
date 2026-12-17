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
