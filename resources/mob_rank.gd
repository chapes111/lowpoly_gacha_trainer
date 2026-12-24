class_name MobRank
extends Resource
## What makes a mob tougher than an ordinary one of its level: multipliers on its HP and on the damage it deals.

@export var hp_mult: float = 1.0
@export var damage_mult: float = 1.0


static func make(hp: float, damage: float) -> MobRank:
	var rank := MobRank.new()
	rank.hp_mult = hp
	rank.damage_mult = damage
	return rank
