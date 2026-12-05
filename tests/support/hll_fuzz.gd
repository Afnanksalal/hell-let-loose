class_name HllFuzz
extends RefCounted
## Deterministic input generators for fuzz tests. Everything takes an HllTestRng, so a
## failing case is reproduced by its seed and iteration number.
##
## Two kinds of input: raw bytes and text (corrupt files, truncated packets) and Variant
## trees (well-formed containers holding wrong types, extreme numbers and hostile sizes).

const MAX_DEPTH: int = 4

const HOSTILE_STRINGS: Array[String] = [
	"",
	" ",
	"\u0001\u001f",
	"\n\r\t",
	"../../etc/passwd",
	"res://project.godot",
	"%s%d%n",
	"null",
	"{}",
	"[]",
	"\u202e\ufeff",
	"\ud83d\ude00",
]
const HOSTILE_NUMBERS: Array[float] = [
	0.0,
	-0.0,
	1.0,
	-1.0,
	0.5,
	1.0e9,
	-1.0e9,
	1.0e15,
	1.7976931348623157e308,
	-1.7976931348623157e308,
	4.9e-324,
	INF,
	-INF,
	NAN,
]

const HOSTILE_INTS: Array[int] = [
	0,
	1,
	-1,
	255,
	65535,
	2147483647,
	-2147483648,
	9223372036854775807,
	-9223372036854775808,
]


## One of the fixed hostile strings, or occasionally a very long one.
static func hostile_string(rng: HllTestRng) -> String:
	if rng.chance(0.05):
		return "x".repeat(rng.pick([1024, 65536]))
	return rng.pick(HOSTILE_STRINGS)


## Any Variant a peer or a file could plausibly smuggle in, at most `depth` levels deep.
static func random_variant(rng: HllTestRng, depth: int = MAX_DEPTH) -> Variant:
	var top: int = 9 if depth > 0 else 6
	match rng.int_in(0, top):
		0:
			return null
		1:
			return rng.chance(0.5)
		2:
			return rng.pick(HOSTILE_INTS)
		3:
			return rng.int_in(-1000, 1000)
		4:
			return rng.pick(HOSTILE_NUMBERS)
		5:
			return hostile_string(rng)
		6:
			return StringName(rng.text(rng.int_in(0, 12)))
		7, 8:
			var list: Array = []
			for i in rng.int_in(0, 6):
				list.append(random_variant(rng, depth - 1))
			return list
		_:
			var map: Dictionary = {}
			for i in rng.int_in(0, 6):
				map[_random_key(rng)] = random_variant(rng, depth - 1)
			return map


## Copy of `value` with a few nodes replaced by random Variants. Keeps most of the
## structure, so required keys usually survive and the parser gets past its first checks.
static func mutate_variant(rng: HllTestRng, value: Variant, rate: float = 0.15) -> Variant:
	if rng.chance(rate):
		return random_variant(rng, 2)
	if value is Dictionary:
		var map: Dictionary = {}
		for key: Variant in value:
			if rng.chance(rate * 0.3):
				continue
			map[key] = mutate_variant(rng, value[key], rate)
		if rng.chance(rate * 0.3):
			map[_random_key(rng)] = random_variant(rng, 2)
		return map
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			if rng.chance(rate * 0.3):
				continue
			list.append(mutate_variant(rng, item, rate))
			if rng.chance(rate * 0.3):
				list.append(mutate_variant(rng, item, rate))
		return list
	return value


## Copy of `source` with random damage: flipped bytes, truncation, inserted junk,
## a chunk cut out, or a chunk repeated.
static func mutate_bytes(rng: HllTestRng, source: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = source.duplicate()
	for step in rng.int_in(1, 4):
		var size: int = out.size()
		match rng.int_in(0, 5):
			0:
				if size > 0:
					var at: int = rng.int_in(0, size - 1)
					out[at] = out[at] ^ (1 << rng.int_in(0, 7))
			1:
				if size > 0:
					out[rng.int_in(0, size - 1)] = rng.int_in(0, 255)
			2:
				out = out.slice(0, rng.int_in(0, size))
			3:
				var junk: PackedByteArray = rng.bytes(rng.int_in(1, 16))
				var at: int = rng.int_in(0, size)
				out = out.slice(0, at) + junk + out.slice(at)
			4:
				if size > 1:
					var from: int = rng.int_in(0, size - 1)
					var to: int = rng.int_in(from, size)
					out = out.slice(0, from) + out.slice(to)
			_:
				if size > 1:
					var from: int = rng.int_in(0, size - 1)
					var to: int = rng.int_in(from, mini(size, from + 64))
					out = out.slice(0, to) + out.slice(from, to) + out.slice(to)
	return out


## JSON text for `value`, optionally damaged at the byte level.
static func to_json_bytes(
	rng: HllTestRng, value: Variant, damage_rate: float = 0.5
) -> PackedByteArray:
	var bytes: PackedByteArray = JSON.stringify(value).to_utf8_buffer()
	if rng.chance(damage_rate):
		return mutate_bytes(rng, bytes)
	return bytes


## A document nested `depth` levels deep, for stack and recursion limits.
static func deeply_nested_json(depth: int) -> String:
	return "[".repeat(depth) + "]".repeat(depth)


static func _random_key(rng: HllTestRng) -> Variant:
	match rng.int_in(0, 3):
		0:
			return hostile_string(rng)
		1:
			return rng.int_in(-5, 5)
		2:
			return StringName(rng.text(rng.int_in(1, 8)))
		_:
			return rng.pick(
				["version", "campaign", "qualities", "journal", "day_index", "rng_seed"]
			)


## Seed for a fuzz run. Set HLL_FUZZ_SEED to replay a failure or to explore a new stream.
static func env_seed(default_seed: int) -> int:
	var raw: String = OS.get_environment("HLL_FUZZ_SEED")
	return raw.to_int() if raw.is_valid_int() else default_seed


## Iteration count for a fuzz loop. HLL_FUZZ_ITERATIONS overrides it, for example for a
## long local run. Keep the default small enough for every pull request.
static func env_iterations(default_count: int) -> int:
	var raw: String = OS.get_environment("HLL_FUZZ_ITERATIONS")
	return raw.to_int() if raw.is_valid_int() and raw.to_int() > 0 else default_count
