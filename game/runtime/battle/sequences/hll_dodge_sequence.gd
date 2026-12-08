class_name HllDodgeSequence
extends HllFightSequence
## Dodge pattern. Falling hazards (a flung toy, a drip, a spooky hand) come down the
## lanes in waves built from parts: a single, a wall with one gap, a sweep that walks
## across the lanes, and a fake that only looks scary. Every player has a position and
## steps one lane at a time. A wave that lands on a player's lane costs that player a
## hit, and the score is the average of what each player dodged.
##
## Action `move`, value the lane to step to (next to the current one).

const KIND: StringName = &"dodge"
const MOVE_GAP_SEC: float = 0.12
const SWEEP_STEP_SEC: float = 0.25
const TELEGRAPH_SEC: float = 0.8
const FIRST_WAVE_SEC: float = 1.6
const WAVE_KINDS: Array[String] = ["single", "single", "wall", "sweep", "fake"]

var lanes: int = 3
## Hazards as {t, lane, wave, fake}.
var _hazards: Array[Dictionary] = []
## Per slot: the position history as [t, lane] pairs.
var _history: Array[Array] = []


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["move"]


func hazards() -> Array[Dictionary]:
	return _hazards.duplicate(true)


## The waves that can hurt (everything but fakes).
func real_waves() -> int:
	var seen: Dictionary = {}
	for hazard in _hazards:
		if not bool(hazard["fake"]):
			seen[int(hazard["wave"])] = true
	return seen.size()


## Where a slot stands at time `t`.
func lane_of_slot(slot: int, t: float) -> int:
	var lane := int((_history[slot][0] as Array)[1])
	for entry: Array in _history[slot]:
		if float(entry[0]) > t:
			break
		lane = int(entry[1])
	return lane


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	if not down or slot < 0 or slot >= party_size:
		return {}
	var here := lane_of_slot(slot, INF)
	var to := here
	if control == HllSequenceInput.Pad.LEFT:
		to = here - 1
	elif control == HllSequenceInput.Pad.RIGHT:
		to = here + 1
	if to == here or to < 0 or to >= lanes:
		return {}
	return {"t": t, "a": "move", "v": float(to), "p": slot}


func _min_gap() -> float:
	return MOVE_GAP_SEC


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var width := 0.7 / float(lanes)
	for lane in lanes:
		out.append(
			prim(
				"rect",
				{"x": 0.15 + lane * width, "y": 0.1, "w": width * 0.95, "h": 0.8, "color": "panel"}
			)
		)
	for hazard in _hazards:
		var ahead := float(hazard["t"]) - t
		if ahead < -0.1 or ahead > TELEGRAPH_SEC:
			continue
		var y := 0.82 - ahead / TELEGRAPH_SEC * 0.7
		var color := "muted" if bool(hazard["fake"]) else "bad"
		out.append(
			prim(
				"circle",
				{
					"x": 0.15 + (int(hazard["lane"]) + 0.5) * width,
					"y": y,
					"r": width * 0.35,
					"color": color
				}
			)
		)
	for s in party_size:
		out.append(
			prim(
				"circle",
				{
					"x": 0.15 + (lane_of_slot(s, t) + 0.5) * width,
					"y": 0.84,
					"r": width * 0.25,
					"color": "ally"
				}
			)
		)
	return out


func _build() -> void:
	lanes = 3 + (1 if difficulty > 0.6 else 0)
	var waves := 6 + int(difficulty * 6.0) + (party_size >> 1)
	_hazards.clear()
	var t := FIRST_WAVE_SEC
	for wave in waves:
		var kind: String = WAVE_KINDS[_rng.range_int(0, WAVE_KINDS.size() - 1)]
		var extent := _add_wave(kind, wave, t)
		t = snappedf(t + extent + lerpf(1.4, 0.8, difficulty) + _rng.next_float() * 0.3, 0.001)
	duration_sec = t + 0.4
	_history.clear()
	for _s in party_size:
		_history.append([[0.0, lanes >> 1]])


## Adds one wave at `t` and returns how long it takes to pass.
func _add_wave(kind: String, wave: int, t: float) -> float:
	match kind:
		"wall":
			var safe := _rng.range_int(0, lanes - 1)
			for lane in lanes:
				if lane != safe:
					_hazards.append({"t": t, "lane": lane, "wave": wave, "fake": false})
			return 0.0
		"sweep":
			var reverse := _rng.chance(0.5)
			for i in lanes:
				var lane := lanes - 1 - i if reverse else i
				_hazards.append(
					{
						"t": snappedf(t + i * SWEEP_STEP_SEC, 0.001),
						"lane": lane,
						"wave": wave,
						"fake": false
					}
				)
			return float(lanes - 1) * SWEEP_STEP_SEC
		"fake":
			_hazards.append(
				{"t": t, "lane": _rng.range_int(0, lanes - 1), "wave": wave, "fake": true}
			)
			return 0.0
	_hazards.append({"t": t, "lane": _rng.range_int(0, lanes - 1), "wave": wave, "fake": false})
	return 0.0


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for hazard in _hazards:
		parts.append(
			"%s:%d:%d:%d" % [hazard["t"], hazard["lane"], hazard["wave"], int(hazard["fake"])]
		)
	return "%d|%s" % [lanes, ",".join(parts)]


func _apply(event: Dictionary) -> Dictionary:
	var slot := int(event["p"])
	var to := int(event["v"])
	if float(to) != float(event["v"]) or to < 0 or to >= lanes:
		return {"ok": false, "reason": "no such lane"}
	var here := lane_of_slot(slot, INF)
	if absi(to - here) != 1:
		return {"ok": false, "reason": "step one lane at a time"}
	_history[slot].append([float(event["t"]), to])
	return {"ok": true, "lane": to}


func _score() -> float:
	var waves := real_waves()
	if waves == 0:
		return 1.0
	var total := 0.0
	for s in party_size:
		var hit_waves: Dictionary = {}
		for hazard in _hazards:
			if (
				not bool(hazard["fake"])
				and lane_of_slot(s, float(hazard["t"])) == int(hazard["lane"])
			):
				hit_waves[int(hazard["wave"])] = true
		total += 1.0 - float(hit_waves.size()) / float(waves)
	return total / float(party_size)
