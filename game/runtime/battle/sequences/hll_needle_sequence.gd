class_name HllNeedleSequence
extends HllFightSequence
## Stop the needle. A needle runs along a bar and the player stops it inside the sweet
## spot. Each round has its own needle motion (a sweep, a sine, a jerky hop between
## stops, an accelerating sweep), its own spot and its own speed, all built from parts.
## With a team the rounds are dealt out in turn, so everyone gets the needle once.
##
## Action `stop`, value ignored (the host reads the needle position from the time).

const KIND: StringName = &"needle"
const FIRST_SEC: float = 0.3
const WINDOW_SEC: float = 2.4
const GAP_SEC: float = 0.5
const MOTIONS: Array[String] = ["sweep", "sine", "jerk", "accel"]

## Rounds as {motion, period, phase, center, zone, stops, dwell}.
var _rounds: Array[Dictionary] = []
## Per round: the needle position it was stopped at, or -1 for not stopped.
var _stopped: Array[float] = []


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["stop"]


func round_count() -> int:
	return _rounds.size()


## The round whose window holds `t`, or -1 between rounds.
func round_at(t: float) -> int:
	var cell := WINDOW_SEC + GAP_SEC
	var r := int(floor((t - FIRST_SEC) / cell))
	if t < FIRST_SEC or r < 0 or r >= _rounds.size():
		return -1
	return r if t - FIRST_SEC - float(r) * cell <= WINDOW_SEC else -1


## The sweet spot of round `r`: {center, zone}.
func spot(r: int) -> Dictionary:
	return {"center": float(_rounds[r]["center"]), "zone": float(_rounds[r]["zone"])}


## The slot whose turn round `r` is.
func owner_of(r: int) -> int:
	return r % party_size


## Needle position 0..1 in round `r` at time `t`.
func needle_at(r: int, t: float) -> float:
	var round_data := _rounds[r]
	var local := t - FIRST_SEC - float(r) * (WINDOW_SEC + GAP_SEC)
	var period := float(round_data["period"])
	var phase := float(round_data["phase"])
	match String(round_data["motion"]):
		"sine":
			return 0.5 + 0.5 * sin(TAU * (local / period + phase))
		"jerk":
			var stops: Array = round_data["stops"]
			var index := int(floor(maxf(local, 0.0) / float(round_data["dwell"]))) % stops.size()
			return float(stops[index])
		"accel":
			return _triangle(local * (1.0 + 0.6 * local / WINDOW_SEC) / period + phase)
	return _triangle(local / period + phase)


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	if not down or control < 0:
		return {}
	return {"t": t, "a": "stop", "v": 0.0, "p": slot}


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r := round_at(t)
	var shown := (
		r
		if r >= 0
		else clampi(int(floor((t - FIRST_SEC) / (WINDOW_SEC + GAP_SEC))), 0, _rounds.size() - 1)
	)
	var spot := _rounds[shown]
	out.append(prim("rect", {"x": 0.1, "y": 0.45, "w": 0.8, "h": 0.1, "color": "panel"}))
	var zone := float(spot["zone"])
	var center := float(spot["center"])
	out.append(
		prim(
			"rect",
			{
				"x": 0.1 + (center - zone * 0.5) * 0.8,
				"y": 0.45,
				"w": zone * 0.8,
				"h": 0.1,
				"color": "good"
			}
		)
	)
	var at := (
		needle_at(shown, t) if r >= 0 else (_stopped[shown] if _stopped[shown] >= 0.0 else 0.0)
	)
	out.append(
		prim("rect", {"x": 0.1 + at * 0.8 - 0.005, "y": 0.4, "w": 0.01, "h": 0.2, "color": "text"})
	)
	out.append(
		prim(
			"label",
			{
				"x": 0.5,
				"y": 0.25,
				"text": "%d/%d  p%d" % [shown + 1, _rounds.size(), owner_of(shown) + 1],
				"color": "muted"
			}
		)
	)
	return out


func _build() -> void:
	var count := maxi(3 + int(difficulty * 2.0), party_size)
	_rounds.clear()
	_stopped.clear()
	for _r in count:
		var center := snappedf(0.2 + 0.6 * _rng.next_float(), 0.01)
		var stops: Array[float] = []
		for _k in 5:
			stops.append(snappedf(_rng.next_float(), 0.01))
		# A jerky needle always rests on the spot once.
		stops[_rng.range_int(0, stops.size() - 1)] = center
		var spot_round: Dictionary = {
			"motion": MOTIONS[_rng.range_int(0, MOTIONS.size() - 1)],
			"period":
			snappedf(lerpf(2.0, 1.0, difficulty) * (0.85 + 0.3 * _rng.next_float()), 0.01),
			"phase": snappedf(_rng.next_float(), 0.01),
			"center": center,
			"zone": snappedf(lerpf(0.24, 0.1, difficulty), 0.001),
			"stops": stops,
			"dwell": snappedf(lerpf(0.4, 0.25, difficulty), 0.01),
		}
		_rounds.append(spot_round)
		_stopped.append(-1.0)
	duration_sec = FIRST_SEC + float(count) * (WINDOW_SEC + GAP_SEC)


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for r in _rounds:
		parts.append(
			"%s:%s:%s:%s:%s" % [r["motion"], r["period"], r["phase"], r["center"], r["stops"]]
		)
	return "|".join(parts)


func _apply(event: Dictionary) -> Dictionary:
	var t := float(event["t"])
	var r := round_at(t)
	if r < 0:
		return {"ok": false, "reason": "no needle is running"}
	if owner_of(r) != int(event["p"]):
		return {"ok": false, "reason": "it is not your turn"}
	if _stopped[r] >= 0.0:
		return {"ok": false, "reason": "the needle is already stopped"}
	var at := needle_at(r, t)
	_stopped[r] = at
	return {"ok": true, "round": r, "needle": at, "closeness": _closeness(r, at)}


func _score() -> float:
	var total := 0.0
	for r in _rounds.size():
		if _stopped[r] >= 0.0:
			total += _closeness(r, _stopped[r])
	return total / float(_rounds.size())


## 1 on the middle of the spot, falling to 0 one spot-width away from it.
func _closeness(r: int, at: float) -> float:
	var spot := _rounds[r]
	var core := float(spot["zone"]) * 0.15
	var d := absf(at - float(spot["center"]))
	if d <= core:
		return 1.0
	return maxf(0.0, 1.0 - (d - core) / float(spot["zone"]))


static func _triangle(x: float) -> float:
	var ph := fposmod(x, 1.0)
	return ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0
