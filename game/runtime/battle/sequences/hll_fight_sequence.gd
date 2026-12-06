class_name HllFightSequence
extends RefCounted
## One fight minigame. This is the shared interface of wave 5: `id`, `setup(seed,
## difficulty, party)`, `input(event)` and `finish() -> {score, events}`.
##
## A sequence is pure and deterministic: the pattern comes from the seed alone, and the
## score comes from the pattern and the input log alone. It never reads a clock, global
## randomness or a node, so the host can build the same sequence from the same seed and
## replay a client's log (`HllSequenceReplay`) to get the score itself.
##
## An input event is `{t, a, v, p}`: `t` seconds since the sequence began, `a` the action
## name (one of `actions()`), `v` a number whose meaning belongs to the kind (a lane, an
## aim position) and `p` the party slot 0..party_size-1 that played it. `input` returns
## `{accepted, reason, ...}`. A refused event is not logged, so a client's log only holds
## events the sequence took. Time never goes back, a slot may not act faster than
## `MAX_PRESS_RATE`, and a log never holds more than `MAX_EVENTS` entries.
##
## A subclass overrides `_build` (make the pattern from `_rng`), `_pattern_signature`
## (the pattern as text, hashed into `pattern_key`), `actions`, `_apply` (validate an
## event first, change state only when it returns ok) and `_score`. `visual` and
## `control_event` give the presentation a draw list and a keyboard/controller mapping.

const MAX_PARTY: int = 6
const MAX_EVENTS: int = 256
## How long after `duration_sec` an event is still taken (a press at the buzzer).
const GRACE_SEC: float = 0.25
const MAX_PRESS_RATE: float = 16.0
const MAX_DURATION_SEC: float = 30.0
const ACTION_PATTERN: String = "^[a-z_]{1,12}$"

## The kind id, the key in `HllSequenceRegistry`.
var id: StringName = &""
var seed_value: int = 0
## 0 is gentle and 1 is the hardest the kind gets.
var difficulty: float = 0.0
var party_size: int = 1
## How long the sequence plays, in seconds.
var duration_sec: float = 0.0
## A 32-bit hash of the generated pattern. Two seeds that make the same pattern share it.
var pattern_key: int = 0

var _rng: HllBattleRng = null
var _events: Array[Dictionary] = []
var _slot_last: Array[float] = []
var _last_t: float = 0.0
var _is_set_up: bool = false
var _is_finished: bool = false
var _result: Dictionary = {}


## The schema of one input event, for the network and for save checks.
static func event_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["t", "a"],
		"fields":
		{
			"t": {"type": "number", "min": 0.0, "max": MAX_DURATION_SEC + 1.0},
			"a": {"type": "string", "pattern": ACTION_PATTERN},
			"v": {"type": "number", "min": -1000000.0, "max": 1000000.0},
			"p": {"type": "int", "min": 0, "max": MAX_PARTY - 1},
		},
	}


## The schema of a whole input log.
static func log_spec() -> Dictionary:
	return {"type": "array", "max": MAX_EVENTS, "items": event_spec()}


## The schema of a log on the wire: one `[t, action index, v, p]` per event. A request
## is at most 8 KB, so a log is sent in this compact form.
static func wire_spec() -> Dictionary:
	var number := {"type": "number", "min": -1000000.0, "max": 1000000.0}
	return {
		"type": "array",
		"max": MAX_EVENTS,
		"items": {"type": "array", "min": 4, "max": 4, "items": number},
	}


## A log as the wire form. `action_names` is `actions()` of the kind. An event with an
## unknown action is dropped, which the host would refuse anyway.
static func pack_events(events: Array, action_names: Array[String]) -> Array:
	var wire: Array = []
	for event: Dictionary in events:
		var index := action_names.find(String(event["a"]))
		if index >= 0:
			wire.append([float(event["t"]), index, float(event["v"]), int(event["p"])])
	return wire


## The log of a wire form, or {error} when an entry does not fit.
static func unpack_events(wire: Array, action_names: Array[String]) -> Dictionary:
	var problem := HllSchema.validate(wire, wire_spec())
	if not problem.is_empty():
		return {"error": problem}
	var events: Array[Dictionary] = []
	for entry: Array in wire:
		var index := int(entry[1])
		if float(index) != float(entry[1]) or index < 0 or index >= action_names.size():
			return {"error": "unknown action index"}
		events.append(
			{
				"t": float(entry[0]),
				"a": action_names[index],
				"v": float(entry[2]),
				"p": int(entry[3])
			}
		)
	return {"error": "", "events": events}


## 32-bit FNV-1a of a text. Stable across runs and platforms.
static func hash_text(text: String) -> int:
	var h: int = 2166136261
	for byte in text.to_utf8_buffer():
		h = ((h ^ byte) * 16777619) & 0xFFFFFFFF
	return h


## Returns "" or why the sequence cannot be made. `party` is one Dictionary per player.
func setup(p_seed: int, p_difficulty: float, party: Array) -> String:
	_is_set_up = false
	if is_nan(p_difficulty) or is_inf(p_difficulty) or p_difficulty < 0.0 or p_difficulty > 1.0:
		return "difficulty must be a number from 0 to 1"
	if party.is_empty() or party.size() > MAX_PARTY:
		return "a sequence needs 1 to %d players" % MAX_PARTY
	for member: Variant in party:
		if not member is Dictionary:
			return "every party entry must be a dictionary"
	seed_value = p_seed
	difficulty = p_difficulty
	party_size = party.size()
	_rng = HllBattleRng.from_seed(p_seed * 31 + hash_text(String(id)))
	_events.clear()
	_slot_last.clear()
	for _i in party_size:
		_slot_last.append(-1.0)
	_last_t = 0.0
	_is_finished = false
	_result = {}
	duration_sec = 0.0
	_build()
	duration_sec = clampf(duration_sec, 0.5, MAX_DURATION_SEC)
	pattern_key = hash_text(
		"%s|%d|%d|%s" % [id, party_size, int(difficulty * 100.0), _pattern_signature()]
	)
	_is_set_up = true
	return ""


## Offers one event. Returns {accepted: bool, reason: String} plus what the kind adds
## (a grade, a hit) for the presentation. A refused event changes nothing.
func input(offered: Dictionary) -> Dictionary:
	var event := offered
	if offered.get("t") is float or offered.get("t") is int:
		# Times are whole milliseconds, so a log survives the wire unchanged.
		event = offered.duplicate()
		event["t"] = snappedf(float(offered["t"]), 0.001)
	var refusal := _refusal_of(event)
	if not refusal.is_empty():
		return {"accepted": false, "reason": refusal}
	var clean: Dictionary = {
		"t": float(event["t"]),
		"a": String(event["a"]),
		"v": float(event.get("v", 0.0)),
		"p": int(event.get("p", 0)),
	}
	var verdict := _apply(clean)
	if not bool(verdict.get("ok", false)):
		return {"accepted": false, "reason": String(verdict.get("reason", "refused"))}
	_events.append(clean)
	_last_t = float(clean["t"])
	_slot_last[int(clean["p"])] = _last_t
	verdict.erase("ok")
	verdict["accepted"] = true
	return verdict


## Ends the sequence. The first call fixes the result; later calls return the same one.
## `score` is in 0..1. `events` is the accepted input log, what the host replays.
func finish() -> Dictionary:
	if not _is_set_up:
		return {"score": 0.0, "events": []}
	if not _is_finished:
		_is_finished = true
		var score := _score()
		if is_nan(score) or is_inf(score):
			score = 0.0
		_result = {"score": clampf(score, 0.0, 1.0), "events": _events.duplicate(true)}
	return _result.duplicate(true)


func is_set_up() -> bool:
	return _is_set_up


func is_finished() -> bool:
	return _is_finished


func event_count() -> int:
	return _events.size()


## The accepted events so far (a copy).
func events() -> Array[Dictionary]:
	return _events.duplicate(true)


## The action names this kind takes.
func actions() -> Array[String]:
	return []


## Localization keys for the kind's name and one-line hint.
func name_key() -> String:
	return "sequence.%s.name" % id


func hint_key() -> String:
	return "sequence.%s.hint" % id


## Moves anything that depends on time and not on events (a held aim). Presentation
## only: it must never change what `finish` returns.
func advance(_t: float) -> void:
	pass


## Events a kind builds from time and its own memory of presses (a batch of mashes), to be
## offered at time `t`. Most kinds have none.
func poll(_t: float, _slot: int) -> Array[Dictionary]:
	return []


## The event for a control pressed or released at `t`, or {} when it means nothing here.
## `control` is an `HllSequenceInput.Pad`.
func control_event(_control: int, _down: bool, _t: float, _slot: int) -> Dictionary:
	return {}


## A draw list for the picture at time `t`. Each entry is one primitive:
## {shape: "rect"|"circle"|"line"|"label", x, y, w, h, r, x2, y2, text, color}. Positions
## and sizes are fractions of the play area, colors are palette ids (see HllSequenceView).
func visual(_t: float) -> Array[Dictionary]:
	return []


## What the player is asked to do right now, as a short phrase key for the caption.
func prompt_key(_t: float) -> String:
	return hint_key()


# ---------------------------------------------------------------- for subclasses


func _build() -> void:
	duration_sec = 5.0


func _pattern_signature() -> String:
	return ""


func _apply(_event: Dictionary) -> Dictionary:
	return {"ok": false, "reason": "this sequence takes no input"}


func _score() -> float:
	return 0.0


## The shortest gap between two events of one slot.
func _min_gap() -> float:
	return 1.0 / MAX_PRESS_RATE


func _refusal_of(event: Dictionary) -> String:
	if not _is_set_up:
		return "the sequence is not set up"
	if _is_finished:
		return "the sequence is over"
	var problem := HllSchema.validate(event, event_spec())
	if not problem.is_empty():
		return problem
	var t := float(event["t"])
	var slot := int(event.get("p", 0))
	var refusal := ""
	if _events.size() >= MAX_EVENTS:
		refusal = "too many events"
	elif slot >= party_size:
		refusal = "no such player slot"
	elif not actions().has(String(event["a"])):
		refusal = "unknown action"
	elif t < _last_t:
		refusal = "events must not go back in time"
	elif t > duration_sec + GRACE_SEC:
		refusal = "the sequence is over"
	elif _slot_last[slot] >= 0.0 and t - _slot_last[slot] < _min_gap() - 0.000001:
		refusal = "too fast"
	return refusal


## A normalized color id from a name; presentation maps ids to palette colors.
static func prim(shape: String, fields: Dictionary) -> Dictionary:
	var out: Dictionary = {"shape": shape, "color": "text"}
	out.merge(fields, true)
	return out
