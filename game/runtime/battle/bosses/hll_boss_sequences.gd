class_name HllBossSequences
extends RefCounted
## Chooses which fight sequence a boss asks for each round, by id. Sequence ids are the kinds
## of the fight sequence framework (`HllSequenceRegistry`); a boss only names them.
##
## `known_ids` is the list of ids the framework can set up. `live` fills it from the registry,
## which is what a real fight uses (D200). A list that is empty makes every id resolve to
## `FALLBACK`, the rhythm lanes, and an id the list does not know also falls back instead of
## failing a night.

const FALLBACK: StringName = &"rhythm"
const NOVELTY_KIND: StringName = &"boss_sequence"

var known_ids: Array[StringName] = []
var novelty: HllBossNovelty = null
var memory: HllBossMemory = null


static func create(
	for_memory: HllBossMemory, for_novelty: HllBossNovelty, known: Array[StringName] = []
) -> HllBossSequences:
	var adapter := HllBossSequences.new()
	adapter.memory = for_memory
	adapter.novelty = for_novelty
	adapter.known_ids = known.duplicate()
	return adapter


## An adapter that knows every kind the sequence registry makes now.
static func live(for_memory: HllBossMemory, for_novelty: HllBossNovelty) -> HllBossSequences:
	return HllBossSequences.create(for_memory, for_novelty, HllSequenceRegistry.kinds())


## The id the framework will actually run for `wanted`.
func resolve(wanted: StringName) -> StringName:
	if known_ids.is_empty():
		return FALLBACK
	return wanted if known_ids.has(wanted) else FALLBACK


## The sequence for one round: the candidate the history has seen least. The last
## sequence is skipped when another choice exists. Ties go to the earlier candidate.
func pick(candidates: Array[StringName], previous: StringName) -> StringName:
	if candidates.is_empty():
		return FALLBACK
	var pool: Array[StringName] = []
	for id in candidates:
		pool.append(resolve(id))
	var allowed: Array[StringName] = []
	for id in pool:
		if id != previous:
			allowed.append(id)
	if not allowed.is_empty():
		pool = allowed
	var best: StringName = pool[0]
	var best_score := -1.0
	for id in pool:
		var fresh := novelty.score(NOVELTY_KIND, id)
		if fresh > best_score:
			best_score = fresh
			best = id
	novelty.mark(NOVELTY_KIND, best)
	memory.record_sequence(best)
	return best
