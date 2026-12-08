class_name HllSequenceReplay
extends RefCounted
## The host's check of a fight sequence. A client sends the input log of the sequence it
## played; the host builds the same sequence from the seed it chose, replays the log
## event by event and takes the score of that replay. The client never sends a score the
## host believes. A log the sequence would have refused at any event is a cheat or a bug
## and is refused as a whole.

## How far ahead of the host clock the last event may be (network and frame slack).
const TIME_SLACK_SEC: float = 0.25
## A score the client states must match the replay within this tolerance.
const SCORE_TOLERANCE: float = 0.02
## A score at or above this is a crit (the move also needs the engine's minimum accuracy).
const CRIT_SCORE: float = 0.92


## Replays `events` of `kind`. `elapsed_sec` is how long the host clock says the round has
## run; pass a negative number to skip that check. `claimed` is the score the client says
## it got, or a negative number for none.
## Returns {ok, error, score, crit, events, kind, pattern_key}.
static func verify(
	kind: StringName,
	seed_value: int,
	difficulty: float,
	party: Array,
	events: Array,
	elapsed_sec: float = -1.0,
	claimed: float = -1.0
) -> Dictionary:
	var out: Dictionary = {
		"ok": false,
		"error": "",
		"score": 0.0,
		"crit": false,
		"events": [],
		"kind": kind,
		"pattern_key": 0
	}
	var sequence := HllSequenceRegistry.create(kind)
	if sequence == null:
		out["error"] = "unknown sequence kind"
		return out
	var problem := sequence.setup(seed_value, difficulty, party)
	if not problem.is_empty():
		out["error"] = problem
		return out
	problem = HllSchema.validate(events, HllFightSequence.log_spec())
	if not problem.is_empty():
		out["error"] = problem
		return out
	for i in events.size():
		var verdict := sequence.input(events[i])
		if not bool(verdict["accepted"]):
			out["error"] = "event %d refused: %s" % [i, verdict["reason"]]
			return out
	var result := sequence.finish()
	var last_t := 0.0 if events.is_empty() else float(events[events.size() - 1]["t"])
	if elapsed_sec >= 0.0 and last_t > elapsed_sec + TIME_SLACK_SEC:
		out["error"] = "an event is later than the round has run"
		return out
	var score := float(result["score"])
	if claimed >= 0.0 and absf(claimed - score) > SCORE_TOLERANCE:
		out["error"] = "the claimed score does not match the log"
		return out
	out["ok"] = true
	out["score"] = score
	out["crit"] = is_crit(score)
	out["events"] = result["events"]
	out["pattern_key"] = sequence.pattern_key
	return out


## `verify` for a log in the wire form (see `HllFightSequence.pack_events`).
static func verify_wire(
	kind: StringName,
	seed_value: int,
	difficulty: float,
	party: Array,
	wire: Array,
	elapsed_sec: float = -1.0,
	claimed: float = -1.0
) -> Dictionary:
	var sequence := HllSequenceRegistry.create(kind)
	if sequence == null:
		return verify(kind, seed_value, difficulty, party, [], elapsed_sec, claimed)
	var unpacked := HllFightSequence.unpack_events(wire, sequence.actions())
	if not String(unpacked["error"]).is_empty():
		var out := verify(kind, seed_value, difficulty, party, [], elapsed_sec, claimed)
		out["ok"] = false
		out["error"] = unpacked["error"]
		return out
	return verify(kind, seed_value, difficulty, party, unpacked["events"], elapsed_sec, claimed)


static func is_crit(score: float) -> bool:
	return score >= CRIT_SCORE


## The accuracy the battle engine takes for a sequence score. The same bounds as the
## rhythm path: finite and inside 0..1.
static func accuracy_for(score: float) -> float:
	return HllBattleRules.bounded_accuracy(score)
