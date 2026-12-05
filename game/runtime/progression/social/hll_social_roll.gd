class_name HllSocialRoll
extends RefCounted
## Deterministic picks for the social systems. A pick depends only on a seed and a salt text,
## never on a clock or the global RNG, so the same save and the same request always give the
## same quest, line or archetype (D160).

const FNV_BASIS: int = -3750763034362895579
const FNV_PRIME: int = 1099511628211
const GOLDEN: int = -7046029254386353131
const MIX_A: int = -4658895280553007687
const MIX_B: int = -7723592293110705685
const POSITIVE_MASK: int = 0x7FFFFFFFFFFFFFFF


## A 64-bit FNV-1a hash of the text, as a signed number.
static func hash_text(text: String) -> int:
	var value: int = FNV_BASIS
	for byte: int in text.to_utf8_buffer():
		value = (value ^ byte) * FNV_PRIME
	return value


## A well-mixed non-negative number from a seed and a salt.
static func roll(seed_value: int, salt: String) -> int:
	var mixed: int = hash_text(salt) ^ (seed_value * GOLDEN)
	mixed += GOLDEN
	mixed = (mixed ^ _shift_right(mixed, 30)) * MIX_A
	mixed = (mixed ^ _shift_right(mixed, 27)) * MIX_B
	mixed = mixed ^ _shift_right(mixed, 31)
	return mixed & POSITIVE_MASK


## A number in 0..count-1. Zero for a count below 1.
static func pick(seed_value: int, salt: String, count: int) -> int:
	if count < 1:
		return 0
	return roll(seed_value, salt) % count


## A number in low..high, both included.
static func between(seed_value: int, salt: String, low: int, high: int) -> int:
	if high <= low:
		return low
	return low + pick(seed_value, salt, high - low + 1)


static func _shift_right(value: int, bits: int) -> int:
	return (value >> bits) & ((1 << (64 - bits)) - 1)
