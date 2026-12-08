class_name HllMashSequence
extends HllFightSequence
## Button-mash tug-of-war. The enemy pulls the rope in surges, lulls and feints that are
## built from parts; every press of every player pulls back. The rope position is worked
## out only at events and at the end, with exact arithmetic, so it does not depend on the
## frame rate of the player. The enemy's strength grows with the party, so a team has to
## pull together. Action `pull`.

const KIND: StringName = &"mash"
const PULL_GAIN: float = 0.04
const BASE_DURATION: float = 7.0
const MAX_MASH_RATE: float = 14.0
## Presses go out in batches, so a team's log stays small.
const BATCH_SEC: float = 0.35
const MAX_BATCH: int = 8
## Pull parts as [name, share of the rope's time, strength multiplier]. A feint is a
## lull that turns into a hard surge.
const PARTS: Array[Dictionary] = [
	{"name": "steady", "mult": [1.0]},
	{"name": "surge", "mult": [1.6]},
	{"name": "lull", "mult": [0.35]},
	{"name": "feint", "mult": [0.2, 1.8]},
	{"name": "jerk", "mult": [1.4, 0.5, 1.4]},
]

## Segments as {t0, t1, rate}: the enemy's pull in presses per second.
var _segments: Array[Dictionary] = []
var _pos: float = 0.0
var _ahead: float = 0.0
var _at: float = 0.0
var _names: PackedStringArray = []
var _pending: Array[int] = []


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["pull"]


## A press is counted, and sent with the others as one batch by `poll`.
func control_event(control: int, down: bool, _t: float, slot: int) -> Dictionary:
	if down and control >= 0 and slot >= 0 and slot < party_size:
		_pending[slot] += 1
	return {}


## The batch of presses of `slot`, once `BATCH_SEC` has passed since its last batch.
func poll(now: float, slot: int) -> Array[Dictionary]:
	var t := snappedf(now, 0.001)
	var out: Array[Dictionary] = []
	if slot < 0 or slot >= party_size or _pending[slot] <= 0:
		return out
	var since := t - maxf(_slot_last[slot], 0.0)
	if since < BATCH_SEC:
		return out
	var count := mini(_pending[slot], batch_limit(since))
	_pending[slot] = 0
	out.append({"t": t, "a": "pull", "v": float(count), "p": slot})
	return out


## The most presses one batch may hold after `since` seconds.
static func batch_limit(since: float) -> int:
	return clampi(int(floor(MAX_MASH_RATE * since)) + 1, 1, MAX_BATCH)


## The rope position now, -1 (lost) to 1 (won), as the presentation draws it.
func rope_at(t: float) -> float:
	return _integrate(_pos, _ahead, _at, maxf(t, _at))[0]


func visual(t: float) -> Array[Dictionary]:
	var pos := rope_at(t)
	var out: Array[Dictionary] = []
	out.append(prim("rect", {"x": 0.1, "y": 0.48, "w": 0.8, "h": 0.04, "color": "muted"}))
	out.append(prim("rect", {"x": 0.49, "y": 0.4, "w": 0.02, "h": 0.2, "color": "text"}))
	var x := 0.5 + pos * 0.4
	out.append(
		prim("circle", {"x": x, "y": 0.5, "r": 0.04, "color": "good" if pos >= 0.0 else "bad"})
	)
	out.append(prim("label", {"x": 0.12, "y": 0.42, "text": "team", "color": "ally"}))
	out.append(prim("label", {"x": 0.88, "y": 0.42, "text": "enemy", "color": "enemy"}))
	var rate := _rate_at(t)
	out.append(
		prim(
			"rect",
			{
				"x": 0.3,
				"y": 0.78,
				"w": 0.4 * clampf(rate / 14.0, 0.0, 1.0),
				"h": 0.03,
				"color": "warn"
			}
		)
	)
	return out


func prompt_key(_t: float) -> String:
	return "sequence.mash.prompt"


func _min_gap() -> float:
	return BATCH_SEC


func _build() -> void:
	duration_sec = BASE_DURATION + 0.5 * float(party_size - 1)
	var base := (2.5 + 4.0 * difficulty) * float(party_size)
	_segments.clear()
	_names.clear()
	var t := 0.0
	while t < duration_sec - 0.001:
		var part: Dictionary = PARTS[_rng.range_int(0, PARTS.size() - 1)]
		var mults: Array = part["mult"]
		var length := snappedf(_rng.next_float() * 0.9 + 0.8, 0.05)
		_names.append(String(part["name"]))
		for m: float in mults:
			var end := minf(duration_sec, snappedf(t + length / float(mults.size()), 0.001))
			if end <= t:
				continue
			_segments.append({"t0": t, "t1": end, "rate": snappedf(base * m, 0.001)})
			t = end
	_pos = 0.0
	_ahead = 0.0
	_at = 0.0
	_pending.clear()
	for _s in party_size:
		_pending.append(0)


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for seg in _segments:
		parts.append("%s>%s@%s" % [seg["t0"], seg["t1"], seg["rate"]])
	return ",".join(parts)


func _apply(event: Dictionary) -> Dictionary:
	var t := float(event["t"])
	var count := int(event["v"])
	var since := t - maxf(_slot_last[int(event["p"])], 0.0)
	if float(count) != float(event["v"]) or count < 1 or count > batch_limit(since):
		return {"ok": false, "reason": "more presses than a hand can make"}
	var moved := _integrate(_pos, _ahead, _at, t)
	_pos = clampf(float(moved[0]) + PULL_GAIN * float(count), -1.0, 1.0)
	_ahead = float(moved[1])
	_at = t
	return {"ok": true, "rope": _pos}


func _score() -> float:
	var moved := _integrate(_pos, _ahead, _at, duration_sec)
	var pos := float(moved[0])
	return 0.5 * (pos + 1.0) * 0.5 + 0.5 * float(moved[1]) / duration_sec


## The enemy's pull rate (presses per second) at `t`.
func _rate_at(t: float) -> float:
	for seg in _segments:
		if t >= float(seg["t0"]) and t < float(seg["t1"]):
			return float(seg["rate"])
	return 0.0


## The rope position and the time it spent on the team's side after the enemy pulls from
## `from` to `to`. The pull only ever lowers the position inside a segment, so the time
## spent ahead is exact: it ends when the position reaches zero.
func _integrate(pos: float, ahead: float, from: float, to: float) -> Array:
	for seg in _segments:
		var start := maxf(float(seg["t0"]), from)
		var end := minf(float(seg["t1"]), to)
		if end <= start:
			continue
		var pull := float(seg["rate"]) * PULL_GAIN
		if pos > 0.0 and pull > 0.0:
			ahead += minf(end - start, pos / pull)
		elif pos > 0.0:
			ahead += end - start
		pos = maxf(-1.0, pos - pull * (end - start))
	return [pos, ahead]
