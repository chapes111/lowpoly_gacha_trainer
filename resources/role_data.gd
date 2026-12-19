class_name RoleData
extends Resource
## What a combat role does to one of the player's creatures in world combat (wild mobs have no role).
## One .tres per role in res://resources/roles/, found through CreatureDB.get_role().

@export var role: CreatureData.Role = CreatureData.Role.DAMAGE
@export var display_name: String = ""
## One letter for tight spots (party frames).
@export var letter: String = ""
@export var hp_mult: float = 1.0
@export var defense_mult: float = 1.0
## Damage abilities.
@export var damage_mult: float = 1.0
## Basic attacks: the healer's stay at full strength, so it can win a fight on its own.
@export var auto_damage_mult: float = 1.0
@export var heal_mult: float = 1.0
@export var threat_mult: float = 1.0
## Reach in metres for auto-attacks and abilities, unless the species (CreatureData.attack_range) or the move
## (MoveData.ability_range) sets its own.
@export var default_range: float = 3.5
