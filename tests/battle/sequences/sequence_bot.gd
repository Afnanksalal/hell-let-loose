class_name HllSequenceBot
extends RefCounted
## A test player, on top of `HllSequenceAutoplayer`.


static func make(
	kind: StringName, seed_value: int, difficulty: float, players: int
) -> HllFightSequence:
	var sequence := HllSequenceRegistry.create(kind)
	var party: Array = []
	for _i in players:
		party.append({})
	var problem := sequence.setup(seed_value, difficulty, party)
	assert(problem.is_empty(), problem)
	return sequence


static func perfect_log(sequence: HllFightSequence) -> Array[Dictionary]:
	return HllSequenceAutoplayer.perfect_log(sequence)


static func play(sequence: HllFightSequence, events: Array[Dictionary]) -> int:
	return HllSequenceAutoplayer.play(sequence, events)


static func safe_path(sequence: HllDodgeSequence, times: Array[float]) -> Array[int]:
	return HllSequenceAutoplayer.safe_path(sequence, times)
