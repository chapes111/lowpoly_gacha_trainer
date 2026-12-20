class_name ThreatTable
extends RefCounted
## How much one wild mob hates each creature of the active trio (by slot). Fixed size, no allocations.
## The mob stays on its current target until another creature passes it by CombatConfig.THREAT_SWITCH, so it
## doesn't flicker between two equals; Taunt forces a target for a few seconds.

var values: PackedFloat32Array = PackedFloat32Array()
## Slot a Taunt forces, or -1, and for how much longer.
var forced: int = -1
var forced_left: float = 0.0


func _init() -> void:
	values.resize(CombatConfig.MAX_ACTIVE_CREATURES)
	values.fill(0.0)


func reset() -> void:
	values.fill(0.0)
	forced = -1
	forced_left = 0.0


func add(slot: int, amount: float) -> void:
	values[slot] += maxf(0.0, amount)


## The creature fainted: its threat is gone and a Taunt of its ends.
func drop(slot: int) -> void:
	values[slot] = 0.0
	if forced == slot:
		forced = -1
		forced_left = 0.0


func top() -> float:
	var best: float = 0.0
	for v: float in values:
		best = maxf(best, v)
	return best


## Puts `slot` a switch margin (plus `bonus`) above everyone and forces it for `seconds`.
func taunt(slot: int, seconds: float, bonus: float) -> void:
	values[slot] = maxf(values[slot], top() * CombatConfig.THREAT_SWITCH) + bonus
	forced = slot
	forced_left = seconds


func tick(delta: float) -> void:
	if forced_left > 0.0:
		forced_left -= delta
		if forced_left <= 0.0:
			forced = -1
			forced_left = 0.0


## The slot to attack: the taunter, else the current target unless another living slot exceeds its threat by
## the switch margin. `alive` is a bit mask of slots that can be attacked. -1 = nobody has any threat.
func pick(current: int, alive: int) -> int:
	if forced >= 0 and alive & (1 << forced):
		return forced
	var best: int = -1
	var best_v: float = 0.0
	for i: int in values.size():
		if alive & (1 << i) and values[i] > best_v:
			best = i
			best_v = values[i]
	if current < 0 or not alive & (1 << current):
		return best
	return best if best >= 0 and best_v > values[current] * CombatConfig.THREAT_SWITCH else current
