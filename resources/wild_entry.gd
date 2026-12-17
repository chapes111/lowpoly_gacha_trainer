class_name WildEntry
extends Resource
## One species in a WildZoneData: how often it appears (relative weight) and at which levels.

@export var species: CreatureData
@export var weight: float = 1.0
@export var min_level: int = 3
@export var max_level: int = 7
