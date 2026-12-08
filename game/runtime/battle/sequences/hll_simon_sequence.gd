class_name HllSimonSequence
extends HllFightSequence
## Simon says, with a baby mobile. The mobile lights four toys in an order that grows each
## round, and the team repeats it. The order is built from short motifs (a repeat, an
## ascent, an echo, a mirror). With a team the symbols are dealt out in turn: each player
## repeats every n-th symbol of the round, so everyone has to watch.
##
## Action `sym`, value the symbol 0..3 (left, down, up, right).

const KIND: StringName = &"simon"
const SYMBOLS: int = 4
const SHOW_STEP_SEC: float = 0.4
const SHOW_LEAD_SEC: float = 0.3
const INPUT_STEP_SEC: float = 0.55
const INPUT_LEAD_SEC: float = 1.0
const ROUND_GAP_SEC: float = 0.2
## Rounds are added while they end before this, so a long sequence stays inside the time cap.
const TIME_BUDGET_SEC: float = 27.5
const MIN_ROUNDS: int = 2
const MAX_LENGTH: int = 12
const MOTIFS: Array[String] = ["repeat", "ascend", "echo", "mirror", "jump"]

var _sequence: Array[int] = []
## Rounds as {start, length, input_start, end}.
var _rounds: Array[Dictionary] = []
var _entered: Array[int] = []
var _correct: int = 0
var _total: int = 0


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["sym"]


func symbols() -> Array[int]:
	return _sequence.duplicate()


func round_count() -> int:
	return _rounds.size()


## When round `r` shows and takes answers: {start, length, input_start, end}.
func round_window(r: int) -> Dictionary:
	return _rounds[r].duplicate()


## The round and phase at `t`: {round, phase: "show"|"input"|"gap", index}. `index` is the
## symbol being shown, or the number of symbols entered so far.
func state_at(t: float) -> Dictionary:
	for r in _rounds.size():
		var data := _rounds[r]
		if t < float(data["start"]) or t > float(data["end"]):
			continue
		if t < float(data["input_start"]):
			var shown := int(floor((t - float(data["start"]) - SHOW_LEAD_SEC) / SHOW_STEP_SEC))
			return {
				"round": r, "phase": "show", "index": clampi(shown, -1, int(data["length"]) - 1)
			}
		return {"round": r, "phase": "input", "index": _entered[r]}
	return {"round": -1, "phase": "gap", "index": 0}


## The slot that enters symbol `index` of a round.
func owner_of(index: int) -> int:
	return index % party_size


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	var lane := HllSequenceInput.lane_of(control)
	if not down or lane < 0:
		return {}
	return {"t": t, "a": "sym", "v": float(lane), "p": slot}


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var state := state_at(t)
	var lit := -1
	if state["phase"] == "show" and int(state["index"]) >= 0:
		var started := float(_rounds[int(state["round"])]["start"]) + SHOW_LEAD_SEC
		var into := t - started - float(state["index"]) * SHOW_STEP_SEC
		if into < SHOW_STEP_SEC * 0.75:
			lit = _sequence[int(state["index"])]
	for s in SYMBOLS:
		out.append(
			prim(
				"circle",
				{
					"x": 0.25 + s * 0.17,
					"y": 0.5,
					"r": 0.07 if lit == s else 0.055,
					"color": "lane%d" % s if lit == s else "panel"
				}
			)
		)
	if int(state["round"]) >= 0:
		var length := int(_rounds[int(state["round"])]["length"])
		out.append(
			prim(
				"label",
				{
					"x": 0.5,
					"y": 0.25,
					"text": "%s %d/%d" % [state["phase"], int(state["index"]), length],
					"color": "muted"
				}
			)
		)
	return out


func prompt_key(t: float) -> String:
	return "sequence.simon.show" if state_at(t)["phase"] == "show" else "sequence.simon.repeat"


func _build() -> void:
	var first := 4 + int(difficulty * 2.0) + (party_size >> 1)
	var count := 3 + int(difficulty * 2.0)
	var longest := mini(MAX_LENGTH, first + count - 1)
	_sequence.clear()
	while _sequence.size() < longest:
		var a := _rng.range_int(0, SYMBOLS - 1)
		var b := _rng.range_int(0, SYMBOLS - 1)
		match MOTIFS[_rng.range_int(0, MOTIFS.size() - 1)]:
			"repeat":
				_sequence.append_array([a, a, b])
			"ascend":
				_sequence.append_array([a, (a + 1) % SYMBOLS, (a + 2) % SYMBOLS])
			"echo":
				_sequence.append_array([a, b, a])
			"mirror":
				_sequence.append_array([a, SYMBOLS - 1 - a, a])
			_:
				_sequence.append_array([a, (a + 2) % SYMBOLS])
	_sequence.resize(longest)
	_rounds.clear()
	_entered.clear()
	_total = 0
	_correct = 0
	var t := 0.2
	for r in count:
		var length := mini(longest, first + r)
		var input_start := t + SHOW_LEAD_SEC + float(length) * SHOW_STEP_SEC
		var end := input_start + INPUT_LEAD_SEC + float(length) * INPUT_STEP_SEC
		if r >= MIN_ROUNDS and end > TIME_BUDGET_SEC:
			break
		_rounds.append(
			{
				"start": snappedf(t, 0.001),
				"length": length,
				"input_start": snappedf(input_start, 0.001),
				"end": snappedf(end, 0.001)
			}
		)
		_entered.append(0)
		_total += length
		t = end + ROUND_GAP_SEC
	duration_sec = t


func _pattern_signature() -> String:
	return (
		"%s|%d"
		% [
			",".join(PackedStringArray(_sequence.map(func(s: int) -> String: return str(s)))),
			_rounds.size()
		]
	)


func _apply(event: Dictionary) -> Dictionary:
	var t := float(event["t"])
	var state := state_at(t)
	if state["phase"] != "input":
		return {"ok": false, "reason": "not the time to answer"}
	var symbol := int(event["v"])
	if float(symbol) != float(event["v"]) or symbol < 0 or symbol >= SYMBOLS:
		return {"ok": false, "reason": "no such symbol"}
	var r := int(state["round"])
	var index := _entered[r]
	if index >= int(_rounds[r]["length"]):
		return {"ok": false, "reason": "the round is complete"}
	if owner_of(index) != int(event["p"]):
		return {"ok": false, "reason": "it is not your symbol"}
	_entered[r] = index + 1
	var right := _sequence[index] == symbol
	if right:
		_correct += 1
	return {"ok": true, "correct": right, "round": r, "index": index}


func _score() -> float:
	return float(_correct) / maxf(1.0, float(_total))
