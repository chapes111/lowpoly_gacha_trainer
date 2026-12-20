class_name SpawnCamp
extends Resource
## One spot in an AreaData where a single mob or a pair lives. Written by tools/generate_camps.py. To move or change a
## camp by hand, edit it and set `locked`: the generator then keeps it as it is.

## Unique in the whole world, e.g. &"goldmeadow_grass_07" (quests can refer to it).
@export var id: StringName
@export var position: Vector3
## Species that can spawn here and their relative weights (same order). A pair is always of one species.
@export var species: Array[CreatureData] = []
@export var weights: PackedFloat32Array = PackedFloat32Array()
@export var min_level: int = 1
@export var max_level: int = 1
@export_range(1, 2) var count: int = 1
@export var wander_radius: float = 10.0
@export var respawn_delay: float = 30.0
@export var locked: bool = false


func pick_species() -> CreatureData:
	var total: float = 0.0
	for w: float in weights:
		total += w
	var roll: float = randf() * total
	for i: int in species.size():
		roll -= weights[i]
		if roll <= 0.0:
			return species[i]
	return species[-1] if not species.is_empty() else null
