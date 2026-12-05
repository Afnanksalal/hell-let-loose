class_name HllItemSeed
extends RefCounted
## Derives a generator seed from the campaign seed and a label such as a reward id or
## "craft:12". FNV-1a over the label's UTF-8 bytes, so the same pair gives the same seed on
## every platform and no global random generator is involved.

const OFFSET: int = 0x811C9DC5
const PRIME: int = 0x01000193
const MASK: int = 0xFFFFFFFF


static func derive(base_seed: int, label: String) -> int:
	var hash_value := (OFFSET ^ (base_seed & MASK)) & MASK
	for byte in label.to_utf8_buffer():
		hash_value = ((hash_value ^ byte) * PRIME) & MASK
	return hash_value


## Picks an index by weight with one draw from the generator. An empty list gives -1.
static func pick(rng: HllBattleRng, weights: Array[float]) -> int:
	if weights.is_empty():
		return -1
	var total := 0.0
	for weight in weights:
		total += maxf(weight, 0.0)
	var roll := rng.next_float() * total
	for i in weights.size():
		roll -= maxf(weights[i], 0.0)
		if roll < 0.0:
			return i
	return weights.size() - 1
