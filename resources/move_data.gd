class_name MoveData
extends Resource
## A battle move. One .tres per move in res://resources/moves/.

@export var id: StringName = &""
@export var display_name: String = ""
@export var element: CreatureData.Element = CreatureData.Element.NORMAL
@export var power: int = 40
@export_range(0.0, 1.0) var accuracy: float = 1.0

@export_group("World combat")
## Real-time ability tuning. -1 = derive from power (CombatMath.cooldown/cast_time/focus_cost); the .tres files keep -1.
@export var cooldown: float = -1.0
@export var focus_cost: float = -1.0
@export var cast_time: float = -1.0
## Metres. -1 = the attacker's CreatureData.attack_range.
@export var ability_range: float = -1.0
