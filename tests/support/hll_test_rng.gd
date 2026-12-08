class_name HllTestRng
extends RefCounted
## Seeded random numbers for tests. Every instance has its own generator, so a test never
## touches the global RNG and a failing seed reproduces the same values.
##
## `fork` derives an independent stream from a label. Give each part of a test its own
## fork so adding a draw in one place does not shift the values drawn elsewhere.

const ALPHANUMERIC: String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

var seed_value: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(p_seed: int = 1) -> void:
	seed_value = p_seed
	_rng.seed = p_seed


## Derived generator. The same parent seed and label always give the same stream.
func fork(label: String) -> HllTestRng:
	return HllTestRng.new(hash("%d/%s" % [seed_value, label]))


## Whole number in lo..hi, both ends included.
func int_in(lo: int, hi: int) -> int:
	return _rng.randi_range(lo, hi)


func float_in(lo: float, hi: float) -> float:
	return _rng.randf_range(lo, hi)


## True with the given probability. 0.0 is never, 1.0 is always.
func chance(probability: float) -> bool:
	if probability <= 0.0:
		return false
	return probability >= 1.0 or _rng.randf() < probability


## One element of a non-empty array.
func pick(items: Array) -> Variant:
	assert(not items.is_empty(), "HllTestRng.pick needs at least one item")
	return items[_rng.randi_range(0, items.size() - 1)]


## A shuffled copy. The input is not changed.
func shuffled(items: Array) -> Array:
	var copy: Array = items.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var held: Variant = copy[i]
		copy[i] = copy[j]
		copy[j] = held
	return copy


func bytes(count: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(maxi(count, 0))
	for i in out.size():
		out[i] = _rng.randi_range(0, 255)
	return out


func text(count: int, alphabet: String = ALPHANUMERIC) -> String:
	var out := ""
	for i in maxi(count, 0):
		out += alphabet[_rng.randi_range(0, alphabet.length() - 1)]
	return out
