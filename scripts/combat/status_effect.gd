class_name StatusEffect
extends RefCounted
## One timed effect on a CombatUnit: how strong, how long, and (for HOT) when it next ticks.
## A unit owns one of these per effect kind and reuses it, so casting in a fight allocates nothing.

var magnitude: float = 0.0
var left: float = 0.0
## Seconds until the next HOT tick.
var tick_left: float = 0.0


func is_active() -> bool:
	return left > 0.0


## Starts or refreshes the effect (recasting never stacks).
func start(p_magnitude: float, seconds: float, tick_every: float = 0.0) -> void:
	magnitude = p_magnitude
	left = seconds
	tick_left = tick_every


func clear() -> void:
	left = 0.0
