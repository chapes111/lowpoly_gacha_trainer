class_name SlotMachineLogic
extends RefCounted
## Pure slot-machine maths (no UI, no tokens). Three independent reels, weighted symbols.
##
## Payout rules (multiplier of the bet):
##   3 matching symbols   -> TRIPLE_PAYOUTS[symbol] x bet
##   first two reels match -> PAIR_PAYOUT x bet (rounded down)
##   anything else        -> 0
## Tweak WEIGHTS / TRIPLE_PAYOUTS and call theoretical_rtp() to keep the economy sane.

enum Symbol { CHERRY, BELL, CLOVER, ORB, GEM, SEVEN }

const SYMBOL_COUNT: int = 6
const REEL_COUNT: int = 3
const PAIR_PAYOUT: float = 0.5

const WEIGHTS: Dictionary = {
	Symbol.CHERRY: 32,
	Symbol.BELL: 24,
	Symbol.CLOVER: 18,
	Symbol.ORB: 13,
	Symbol.GEM: 8,
	Symbol.SEVEN: 5,
}

const TRIPLE_PAYOUTS: Dictionary = {
	Symbol.CHERRY: 8,
	Symbol.BELL: 14,
	Symbol.CLOVER: 28,
	Symbol.ORB: 55,
	Symbol.GEM: 130,
	Symbol.SEVEN: 350,
}

const LABELS: Dictionary = {
	Symbol.CHERRY: "CHERRY",
	Symbol.BELL: "BELL",
	Symbol.CLOVER: "CLOVER",
	Symbol.ORB: "ORB",
	Symbol.GEM: "GEM",
	Symbol.SEVEN: "SEVEN",
}

const COLORS: Dictionary = {
	Symbol.CHERRY: Color(0.85, 0.15, 0.2),
	Symbol.BELL: Color(0.95, 0.75, 0.2),
	Symbol.CLOVER: Color(0.25, 0.7, 0.3),
	Symbol.ORB: Color(0.3, 0.55, 0.95),
	Symbol.GEM: Color(0.7, 0.35, 0.95),
	Symbol.SEVEN: Color(1.0, 0.5, 0.1),
}


class SpinResult extends RefCounted:
	var reels: Array[int] = []
	var bet: int = 0
	var payout: int = 0
	## &"loss", &"pair", &"triple" or &"jackpot" (triple SEVEN)
	var kind: StringName = &"loss"
	var symbol: int = -1


static func total_weight() -> int:
	var total: int = 0
	for w: int in WEIGHTS.values():
		total += w
	return total


static func roll_symbol() -> int:
	var roll: int = randi_range(1, total_weight())
	var running: int = 0
	for sym: int in WEIGHTS:
		running += int(WEIGHTS[sym])
		if roll <= running:
			return sym
	return Symbol.CHERRY


static func spin(bet: int) -> SpinResult:
	var reels: Array[int] = []
	for i: int in REEL_COUNT:
		reels.append(roll_symbol())
	return evaluate(reels, bet)


static func evaluate(reels: Array[int], bet: int) -> SpinResult:
	var result := SpinResult.new()
	result.reels = reels
	result.bet = bet
	if reels[0] == reels[1] and reels[1] == reels[2]:
		var mult: int = TRIPLE_PAYOUTS[reels[0]]
		result.payout = bet * mult
		result.symbol = reels[0]
		result.kind = &"jackpot" if reels[0] == Symbol.SEVEN else &"triple"
	elif reels[0] == reels[1]:
		result.payout = floori(float(bet) * PAIR_PAYOUT)
		result.symbol = reels[0]
		result.kind = &"pair"
	return result


## Exact expected return per token wagered (1.0 = break-even). Evaluated at bet 100
## so integer rounding of the pair payout does not distort it.
static func theoretical_rtp() -> float:
	var total: float = float(total_weight())
	var expected: float = 0.0
	for a: int in WEIGHTS:
		for b: int in WEIGHTS:
			for c: int in WEIGHTS:
				var p: float = (
					(float(WEIGHTS[a]) / total)
					* (float(WEIGHTS[b]) / total)
					* (float(WEIGHTS[c]) / total)
				)
				var reels: Array[int] = [a, b, c]
				expected += p * float(evaluate(reels, 100).payout) / 100.0
	return expected


static func paytable_lines() -> Array[String]:
	var lines: Array[String] = []
	for sym: int in [Symbol.SEVEN, Symbol.GEM, Symbol.ORB, Symbol.CLOVER, Symbol.BELL, Symbol.CHERRY]:
		lines.append("3x %s   pays  x%d" % [LABELS[sym], TRIPLE_PAYOUTS[sym]])
	lines.append("Any pair on reels 1-2   pays  x%.1f" % PAIR_PAYOUT)
	return lines
