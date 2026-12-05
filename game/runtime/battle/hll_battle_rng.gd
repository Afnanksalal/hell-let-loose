class_name HllBattleRng
extends RefCounted
## Seeded xorshift32 generator. Its whole state is one integer, so a battle can
## be replayed or checkpointed from (seed, draws). Never touches global RNG.

const MASK := 0xFFFFFFFF
const RANGE := 4294967296.0

var state: int = 1
var draws: int = 0


static func from_seed(seed_value: int) -> HllBattleRng:
	var rng := HllBattleRng.new()
	rng.state = HllBattleRng._mix(seed_value)
	return rng


## Spreads any integer seed over the nonzero 32-bit range (never returns 0).
static func _mix(seed_value: int) -> int:
	var x := (seed_value ^ (seed_value >> 32)) & MASK
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & MASK
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & MASK
	x = (x ^ (x >> 16)) & MASK
	return x if x != 0 else 0x9E3779B9


func next_u32() -> int:
	var x := state
	x = (x ^ (x << 13)) & MASK
	x = x ^ (x >> 17)
	x = (x ^ (x << 5)) & MASK
	state = x
	draws += 1
	return x


## Float in [0, 1).
func next_float() -> float:
	return float(next_u32()) / RANGE


## Integer in [low, high], inclusive. Swapped bounds are corrected.
func range_int(low: int, high: int) -> int:
	if high < low:
		var swap := low
		low = high
		high = swap
	return low + next_u32() % (high - low + 1)


func chance(probability: float) -> bool:
	return next_float() < probability
