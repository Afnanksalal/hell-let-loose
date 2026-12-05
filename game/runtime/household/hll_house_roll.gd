class_name HllHouseRoll
extends RefCounted
## Stateless seeded dice for the household. A roll is a pure function of the household
## seed and the facts that name it (day, second, a salt), so nothing has to be saved to
## replay it and two peers always agree. Never touches the global random generator.

const MULTIPLIER_A: int = 0x2545F4914F6CDD1D
const MULTIPLIER_B: int = 0x27BB2EE687B0B0FD
const SCALE: float = 9007199254740992.0


## A number in [0, 1) for the named event.
static func roll(seed_value: int, day: int, second: int, salt: int) -> float:
	var x: int = seed_value * MULTIPLIER_A + 0x1F83D9AB
	x = _mix(x + day * MULTIPLIER_B)
	x = _mix(x + second * MULTIPLIER_A + 0x5BE0CD19)
	x = _mix(x + salt * MULTIPLIER_B + 0x1)
	return float(_shr(x, 11)) / SCALE


static func _mix(value: int) -> int:
	var x: int = value
	x = x ^ _shr(x, 33)
	x = x * MULTIPLIER_A
	x = x ^ _shr(x, 29)
	x = x * MULTIPLIER_B
	x = x ^ _shr(x, 32)
	return x


## Logical right shift (GDScript's `>>` keeps the sign).
static func _shr(value: int, bits: int) -> int:
	return (value >> bits) & ((1 << (64 - bits)) - 1)
