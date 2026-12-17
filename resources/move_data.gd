class_name MoveData
extends Resource
## A battle move. One .tres per move in res://resources/moves/.

@export var id: StringName = &""
@export var display_name: String = ""
@export var element: CreatureData.Element = CreatureData.Element.NORMAL
@export var power: int = 40
@export_range(0.0, 1.0) var accuracy: float = 1.0
