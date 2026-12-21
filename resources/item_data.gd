class_name ItemData
extends Resource
## An item (resources/items/*.tres). Counts live in SaveData.inventory, keyed by `id`.
## QUEST items drop for an active quest only: never sold, bought or used, and taken on turn-in or abandon.

enum Kind { ORB, HEAL, REVIVE, QUEST }

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
## Shop price in tokens. Selling pays Economy.SELL_RATE of this.
@export var price: int = 10
@export var kind: Kind = Kind.ORB
## ORB: catch-chance multiplier. HEAL: HP restored (-1 = full). REVIVE: fraction of max HP restored.
@export var power: float = 1.0
@export var tier_color: Color = Color(0.85, 0.85, 0.85)
