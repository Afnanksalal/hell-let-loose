class_name HllChordSequence
extends HllFightSequence
## Team combo chord. Chords arrive on a beat, and every button of a chord has to be hit
## at nearly the same moment. Alone, one player presses two or three buttons together.
## As a team, each player owns one button of every chord and the team has to land them
## together. Presses that belong to no chord count against the score, so mashing does not
## pay.
##
## Action `btn`, value the button 0..3 (left, down, up, right).

const KIND: StringName = &"chord"
const BUTTONS: int = 4
const FIRST_SEC: float = 1.6
const SHOW_SEC: float = 1.3
const STRAY_PENALTY: float = 0.5

var window_sec: float = 0.3
var sync_sec: float = 0.15

## Chords as {t, pairs: [[slot, button], ...]}.
var _chords: Array[Dictionary] = []


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["btn"]


func chords() -> Array[Dictionary]:
	return _chords.duplicate(true)


## The buttons of one chord are pressed together, so a player may press them at once.
func _min_gap() -> float:
	return 0.0


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	var lane := HllSequenceInput.lane_of(control)
	if not down or lane < 0:
		return {}
	return {"t": t, "a": "btn", "v": float(lane), "p": slot}


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in BUTTONS:
		out.append(prim("circle", {"x": 0.25 + s * 0.17, "y": 0.8, "r": 0.05, "color": "panel"}))
	for chord in _chords:
		var ahead := float(chord["t"]) - t
		if ahead < -window_sec or ahead > SHOW_SEC:
			continue
		var y := 0.8 - ahead / SHOW_SEC * 0.6
		for pair: Array in chord["pairs"]:
			out.append(
				prim(
					"circle",
					{
						"x": 0.25 + int(pair[1]) * 0.17,
						"y": y,
						"r": 0.04,
						"color": "lane%d" % int(pair[1])
					}
				)
			)
			out.append(
				prim(
					"label",
					{
						"x": 0.25 + int(pair[1]) * 0.17,
						"y": y,
						"text": "p%d" % (int(pair[0]) + 1),
						"color": "text"
					}
				)
			)
	return out


func _build() -> void:
	window_sec = snappedf(lerpf(0.35, 0.2, difficulty), 0.001)
	sync_sec = snappedf(lerpf(0.22, 0.12, difficulty), 0.001)
	var count := 6 + int(difficulty * 6.0) + (1 if party_size > 1 else 0)
	_chords.clear()
	var t := FIRST_SEC
	for _i in count:
		var pairs: Array[Array] = []
		if party_size == 1:
			var size := 2 + (1 if difficulty > 0.6 else 0)
			for button in _shuffled_buttons().slice(0, size):
				pairs.append([0, button])
		else:
			for slot in party_size:
				pairs.append([slot, _rng.range_int(0, BUTTONS - 1)])
		_chords.append({"t": snappedf(t, 0.001), "pairs": pairs})
		t += lerpf(1.5, 0.9, difficulty) + _rng.next_float() * 0.2
	duration_sec = t + 0.2


func _shuffled_buttons() -> Array[int]:
	var order: Array[int] = [0, 1, 2, 3]
	for i in range(order.size() - 1, 0, -1):
		var j := _rng.range_int(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap
	return order


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for chord in _chords:
		parts.append("%s=%s" % [chord["t"], chord["pairs"]])
	return "|".join(parts)


func _apply(event: Dictionary) -> Dictionary:
	var button := int(event["v"])
	if float(button) != float(event["v"]) or button < 0 or button >= BUTTONS:
		return {"ok": false, "reason": "no such button"}
	return {"ok": true}


func _score() -> float:
	var used: Dictionary = {}
	var total := 0.0
	for chord in _chords:
		var matched_times: Array[float] = []
		var pairs: Array = chord["pairs"]
		for pair: Array in pairs:
			var best := -1
			var best_d := window_sec + 0.000001
			for i in _events.size():
				var e := _events[i]
				if used.has(i) or int(e["p"]) != int(pair[0]) or int(e["v"]) != int(pair[1]):
					continue
				var d := absf(float(e["t"]) - float(chord["t"]))
				if d < best_d:
					best_d = d
					best = i
			if best >= 0:
				used[best] = true
				matched_times.append(float(_events[best]["t"]))
		var share := float(matched_times.size()) / float(pairs.size())
		var factor := 1.0
		if matched_times.size() > 1:
			var span: float = matched_times.max() - matched_times.min()
			factor = 1.0 if span <= sync_sec + 0.000001 else 0.5
		total += share * factor
	var strays := _events.size() - used.size()
	return total / float(_chords.size()) - STRAY_PENALTY * float(strays) / float(_chords.size())
