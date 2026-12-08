class_name HllCrawlSequence
extends HllFightSequence
## Crawl race. Each player crawls by alternating left and right knees, and a rival baby
## crawls beside them at a pace that sprints, naps and wobbles in segments built from
## parts. Hitting the same knee twice is a stumble that locks the player out for a
## moment. The score is the team's average distance against the rival's distance.
##
## Actions `left` and `right`.

const KIND: StringName = &"crawl"
const BASE_DURATION: float = 8.0
const STUMBLE_LOCK_SEC: float = 0.35
const MAX_CRAWL_RATE: float = 8.0
## The distance ratio that earns the full score.
const FULL_SCORE_RATIO: float = 1.4
const PACES: Array[Dictionary] = [
	{"name": "steady", "mult": 1.0},
	{"name": "sprint", "mult": 1.5},
	{"name": "nap", "mult": 0.3},
	{"name": "wobble", "mult": 0.8},
]

## Rival segments as {t0, t1, speed} (steps per second).
var _segments: Array[Dictionary] = []
var _rival_total: float = 0.0
var _steps: Array[int] = []
var _last_foot: Array[String] = []
var _lock_until: Array[float] = []
var _stumbles: int = 0


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["left", "right"]


func rival_total() -> float:
	return _rival_total


func stumbles() -> int:
	return _stumbles


func steps_of(slot: int) -> int:
	return _steps[slot]


## How far the rival has crawled by `t`, in steps.
func rival_at(t: float) -> float:
	var total := 0.0
	for seg in _segments:
		var span := minf(t, float(seg["t1"])) - float(seg["t0"])
		if span > 0.0:
			total += span * float(seg["speed"])
	return total


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	if not down or slot < 0 or slot >= party_size:
		return {}
	var foot := ""
	if control == HllSequenceInput.Pad.LEFT:
		foot = "left"
	elif control == HllSequenceInput.Pad.RIGHT:
		foot = "right"
	else:
		foot = "right" if _last_foot[slot] == "left" else "left"
	return {"t": t, "a": foot, "v": 0.0, "p": slot}


func _min_gap() -> float:
	return 1.0 / MAX_CRAWL_RATE


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var scale := maxf(1.0, _rival_total * FULL_SCORE_RATIO)
	out.append(prim("rect", {"x": 0.08, "y": 0.2, "w": 0.84, "h": 0.03, "color": "panel"}))
	out.append(
		prim(
			"circle",
			{
				"x": 0.08 + 0.84 * clampf(rival_at(t) / scale, 0.0, 1.0),
				"y": 0.21,
				"r": 0.03,
				"color": "enemy"
			}
		)
	)
	for s in party_size:
		var y := 0.38 + 0.5 * float(s) / float(party_size)
		out.append(prim("rect", {"x": 0.08, "y": y, "w": 0.84, "h": 0.02, "color": "panel"}))
		out.append(
			prim(
				"circle",
				{
					"x": 0.08 + 0.84 * clampf(float(_steps[s]) / scale, 0.0, 1.0),
					"y": y,
					"r": 0.03,
					"color": "ally"
				}
			)
		)
		if t < _lock_until[s]:
			out.append(prim("label", {"x": 0.5, "y": y - 0.03, "text": "oops", "color": "warn"}))
	return out


func _build() -> void:
	# A log holds at most `MAX_EVENTS` presses, so a big team crawls a shorter track.
	duration_sec = BASE_DURATION * minf(1.0, 4.0 / float(party_size))
	var base := 2.5 + 3.0 * difficulty
	_segments.clear()
	var t := 0.0
	while t < duration_sec - 0.001:
		var pace: Dictionary = PACES[_rng.range_int(0, PACES.size() - 1)]
		var end := minf(duration_sec, snappedf(t + 1.0 + _rng.next_float(), 0.05))
		_segments.append({"t0": t, "t1": end, "speed": snappedf(base * float(pace["mult"]), 0.001)})
		t = end
	_rival_total = rival_at(duration_sec)
	_steps.clear()
	_last_foot.clear()
	_lock_until.clear()
	for _s in party_size:
		_steps.append(0)
		_last_foot.append("")
		_lock_until.append(0.0)
	_stumbles = 0


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for seg in _segments:
		parts.append("%s>%s@%s" % [seg["t0"], seg["t1"], seg["speed"]])
	return ",".join(parts)


func _apply(event: Dictionary) -> Dictionary:
	var slot := int(event["p"])
	var t := float(event["t"])
	var foot := String(event["a"])
	if t < _lock_until[slot]:
		return {"ok": true, "moved": false, "locked": true}
	if foot == _last_foot[slot]:
		_lock_until[slot] = t + STUMBLE_LOCK_SEC
		_stumbles += 1
		return {"ok": true, "moved": false, "stumble": true}
	_last_foot[slot] = foot
	_steps[slot] += 1
	return {"ok": true, "moved": true, "steps": _steps[slot]}


func _score() -> float:
	var total := 0.0
	for steps in _steps:
		total += float(steps)
	var average := total / float(party_size)
	return (average / maxf(1.0, _rival_total)) / FULL_SCORE_RATIO
