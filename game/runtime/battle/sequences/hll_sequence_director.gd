class_name HllSequenceDirector
extends RefCounted
## Chooses the fight sequence for a move. The choice is a pure function of the battle seed,
## the round, the player's slot and the move, so the host and every client reach the same
## plan without sending it. For one slot and one move kind the director walks through all
## the kinds that suit it in a seeded order before it repeats one.
##
## The history keeps a save from meeting the same pattern twice: `fresh_battle_seed`
## picks a battle seed whose first rounds produce patterns the save has not seen.

const MOVE_KINDS: int = 4
## How many rounds `fresh_battle_seed` checks ahead, and how many seeds it tries.
const LOOKAHEAD_ROUNDS: int = 8
const MAX_SEED_TRIES: int = 64
const SEED_STEP: int = 7919


## 0..1 difficulty from the round (a battle gets harder) and the number of players.
static func difficulty_for(round_number: int, players: int) -> float:
	return clampf(
		0.2 + 0.07 * float(maxi(round_number, 1) - 1) + 0.04 * float(maxi(players, 1) - 1), 0.0, 1.0
	)


## The plan for one move: {kind, seed, difficulty}. `move_kind` is an `HllMove.Kind`.
static func plan(
	battle_seed: int, round_number: int, slot: int, move_kind: int, players: int = 1
) -> Dictionary:
	var candidates := HllSequenceRegistry.kinds_for(move_kind)
	if candidates.is_empty():
		candidates.append(HllRhythmSequence.KIND)
	var order := HllBattleRng.from_seed(battle_seed * 31 + slot * 131 + move_kind * 17 + 7)
	for i in range(candidates.size() - 1, 0, -1):
		var j := order.range_int(0, i)
		var swap := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = swap
	var round_index := maxi(round_number, 1) - 1
	var mixed := HllFightSequence.hash_text("%d|%d|%d" % [battle_seed, round_number, slot])
	return {
		"kind": candidates[round_index % candidates.size()],
		"seed": mixed,
		"difficulty": difficulty_for(round_number, players),
	}


## The plan for a fighter's seat. The slot is a hash of the seat id, so every peer
## derives the same one without agreeing on an order.
static func plan_for_seat(
	battle_seed: int, round_number: int, seat: StringName, move_kind: int
) -> Dictionary:
	var slot := HllFightSequence.hash_text(String(seat)) & 0xFFFF
	return plan(battle_seed, round_number, slot, move_kind, 1)


## The party a seat's sequence is built for: the one player of that seat.
static func party_for(seat: StringName) -> Array:
	return [{"id": String(seat)}]


## Builds the sequence of a plan for `party` (an array of dictionaries). Null when the plan
## names an unknown kind or setup refuses.
static func build(sequence_plan: Dictionary, party: Array) -> HllFightSequence:
	var sequence := HllSequenceRegistry.create(StringName(sequence_plan["kind"]))
	if sequence == null:
		return null
	if not (
		sequence
		. setup(int(sequence_plan["seed"]), float(sequence_plan["difficulty"]), party)
		. is_empty()
	):
		return null
	return sequence


## The pattern key a plan would make, or -1 when it cannot be built.
static func key_of(sequence_plan: Dictionary, players: int = 1) -> int:
	var party: Array = []
	for _i in players:
		party.append({})
	var sequence := build(sequence_plan, party)
	return sequence.pattern_key if sequence != null else -1


## Picks a battle seed near `base` whose plans for the first rounds are all new to
## `history`. Returns {seed, fresh}. `fresh` is false when no tried seed was clean, and
## then the seed is the last one tried. It looks at every move kind, so it holds
## whatever moves the player picks.
static func fresh_battle_seed(base: int, history: HllSequenceHistory, seats: Array) -> Dictionary:
	var candidate := base
	for _attempt in MAX_SEED_TRIES:
		if _is_fresh(candidate, history, seats):
			return {"seed": candidate, "fresh": true}
		candidate += SEED_STEP
	return {"seed": candidate - SEED_STEP, "fresh": false}


## Notes a played sequence in the history (its pattern and its kind).
static func record(history: HllSequenceHistory, kind: StringName, key: int) -> void:
	history.mark_key(key)
	history.note_kind(kind)


static func _is_fresh(battle_seed: int, history: HllSequenceHistory, seats: Array) -> bool:
	for round_number in range(1, LOOKAHEAD_ROUNDS + 1):
		for seat: Variant in seats:
			for move_kind in MOVE_KINDS:
				var key := key_of(
					plan_for_seat(battle_seed, round_number, StringName(seat), move_kind), 1
				)
				if key >= 0 and history.has_seen(key):
					return false
	return true
