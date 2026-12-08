class_name HllRhythmSequence
extends HllFightSequence
## The four-lane note chart, on the sequence interface. Judging is `HllChartRun` and
## `HllRhythmJudge`, the same code the battle scene uses, so a score here equals the
## accuracy of the legacy rhythm path for the same presses.
##
## The pattern is built from bar phrases (a stair, a bounce, a gallop...) that are
## mirrored and shifted across the lanes, so two seeds rarely share a chart. An authored
## chart (`set_chart`) replaces the generated one and works as a seed of the pool. With
## more than one player the notes are dealt out in turn: each player plays every n-th
## note, and a press on someone else's note counts for nothing.
##
## Action `lane`, value 0..3 (left, down, up, right).

const KIND: StringName = &"rhythm"
const LANES: int = 4
const BEATS_PER_BAR: float = 4.0
const LEAD_IN_BEATS: float = 2.0
const TAIL_SEC: float = 0.6
const MAX_CHART_NOTES: int = 128
const MAX_CHART_BEATS: float = 64.0
## Each phrase: its easiest difficulty and its notes as [beat in the bar, lane].
const PHRASES: Array[Dictionary] = [
	{"min": 0.0, "notes": [[0.0, 0], [1.0, 1], [2.0, 2], [3.0, 3]]},
	{"min": 0.0, "notes": [[0.0, 0], [1.0, 3], [2.0, 0], [3.0, 3]]},
	{"min": 0.0, "notes": [[0.0, 2], [1.0, 2], [2.0, 2], [3.0, 2]]},
	{"min": 0.0, "notes": [[0.0, 1], [2.0, 3]]},
	{"min": 0.2, "notes": [[0.0, 1], [0.5, 1], [2.0, 2], [2.5, 2]]},
	{"min": 0.3, "notes": [[0.0, 0], [1.5, 1], [2.0, 2], [3.5, 3]]},
	{"min": 0.5, "notes": [[0.0, 0], [0.5, 1], [1.0, 2], [2.0, 3], [2.5, 2], [3.0, 1]]},
	{
		"min": 0.6,
		"notes": [[0.0, 0], [0.5, 2], [1.0, 1], [1.5, 3], [2.0, 0], [2.5, 2], [3.0, 1], [3.5, 3]]
	},
]
## An authored chart ({beat, lane} notes). Set it before `setup`.
var authored_chart: Array = []

var _chart: Array[Dictionary] = []
var _runs: Array[HllChartRun] = []
## Per slot: the chart indices that player plays.
var _owned: Array[Array] = []
var _length_beats: float = 0.0


func _init() -> void:
	id = KIND


## Uses `chart` instead of a generated one. Returns "" or why it was refused.
func set_chart(chart: Array) -> String:
	if chart.size() > MAX_CHART_NOTES:
		return "chart has too many notes"
	for note: Variant in chart:
		if (
			not note is Dictionary
			or not (note as Dictionary).has("beat")
			or not (note as Dictionary).has("lane")
		):
			return "a note needs a beat and a lane"
		var beat := float((note as Dictionary)["beat"])
		var lane := int((note as Dictionary)["lane"])
		if is_nan(beat) or beat < 0.0 or beat > MAX_CHART_BEATS or lane < 0 or lane >= LANES:
			return "a note is out of range"
	authored_chart = chart.duplicate(true)
	return ""


func actions() -> Array[String]:
	return ["lane"]


## The chart as {beat, lane} notes in order.
func chart() -> Array[Dictionary]:
	return _chart.duplicate(true)


## The legacy hit log of a solo run, one {t, w} per note, as `HllNetBattle` takes it.
func hit_log() -> Array[Dictionary]:
	if _runs.is_empty() or party_size != 1:
		return []
	_runs[0].update(INF)
	return _runs[0].hit_log()


func advance(t: float) -> void:
	for run in _runs:
		run.update(t)


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	var lane := HllSequenceInput.lane_of(control)
	if not down or lane < 0:
		return {}
	return {"t": t, "a": "lane", "v": float(lane), "p": slot}


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var spb := HllBattleClock.seconds_per_beat()
	for lane in LANES:
		out.append(
			prim(
				"rect",
				{"x": 0.2 + lane * 0.15, "y": 0.84, "w": 0.12, "h": 0.07, "color": "lane%d" % lane}
			)
		)
	for s in _runs.size():
		var run := _runs[s]
		for k in _owned[s].size():
			if run.grades[k] != HllChartRun.PENDING:
				continue
			var ahead: float = run.times[k] - t
			if ahead > 1.6 or ahead < -HllRhythmJudge.OK_SEC:
				continue
			var lane: int = run.lanes[k]
			var y := 0.84 - ahead / 1.6 * 0.74
			out.append(
				prim(
					"circle",
					{"x": 0.26 + lane * 0.15, "y": y, "r": 0.035, "color": "lane%d" % lane}
				)
			)
	out.append(
		prim(
			"label",
			{
				"x": 0.5,
				"y": 0.06,
				"text": "%d" % maxi(0, int((duration_sec - t) / spb)),
				"color": "muted"
			}
		)
	)
	return out


func _build() -> void:
	_chart.clear()
	if not authored_chart.is_empty():
		for note: Dictionary in authored_chart:
			_chart.append({"beat": float(note["beat"]), "lane": int(note["lane"])})
	else:
		_generate()
	_chart.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return a["beat"] < b["beat"] or (a["beat"] == b["beat"] and a["lane"] < b["lane"])
	)
	_length_beats = 0.0
	for note in _chart:
		_length_beats = maxf(_length_beats, float(note["beat"]))
	_runs.clear()
	_owned.clear()
	var parts: Array[Array] = []
	for s in party_size:
		parts.append([])
		_owned.append([])
	for i in _chart.size():
		(parts[i % party_size] as Array).append(_chart[i])
		(_owned[i % party_size] as Array).append(i)
	var spb := HllBattleClock.seconds_per_beat()
	var last := 0.0
	for s in party_size:
		var run := HllChartRun.new(parts[s], spb, LEAD_IN_BEATS)
		_runs.append(run)
		last = maxf(last, run.last_note_time())
	duration_sec = last + HllRhythmJudge.OK_SEC + TAIL_SEC


func _generate() -> void:
	var bars := 2 + int(difficulty * 4.0) + (1 if party_size > 1 else 0)
	var pool: Array[Dictionary] = []
	for phrase in PHRASES:
		if float(phrase["min"]) <= difficulty:
			pool.append(phrase)
	var seen: Dictionary = {}
	for bar in bars:
		var phrase: Dictionary = pool[_rng.range_int(0, pool.size() - 1)]
		var mirror := _rng.chance(0.5)
		var shift := _rng.range_int(0, LANES - 1)
		for note: Array in phrase["notes"]:
			var lane := int(note[1])
			if mirror:
				lane = LANES - 1 - lane
			lane = (lane + shift) % LANES
			var beat := float(bar) * BEATS_PER_BAR + float(note[0])
			var key := str(beat)
			if not seen.has(key):
				seen[key] = true
				_chart.append({"beat": beat, "lane": lane})
		if difficulty > 0.3 and _rng.chance(0.15 + 0.35 * difficulty):
			var extra_beat := float(bar) * BEATS_PER_BAR + 3.5
			var extra_lane := _rng.range_int(0, LANES - 1)
			var extra_key := str(extra_beat)
			if not seen.has(extra_key):
				seen[extra_key] = true
				_chart.append({"beat": extra_beat, "lane": extra_lane})


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for note in _chart:
		parts.append("%s.%d" % [note["beat"], note["lane"]])
	return ",".join(parts)


func _apply(event: Dictionary) -> Dictionary:
	var lane := int(event["v"])
	if float(lane) != float(event["v"]) or lane < 0 or lane >= LANES:
		return {"ok": false, "reason": "lane must be 0 to 3"}
	var hit := _runs[int(event["p"])].press(lane, float(event["t"]))
	if hit.is_empty():
		return {"ok": true, "grade": -1}
	return {
		"ok": true,
		"grade": int(hit["grade"]),
		"note": int(_owned[int(event["p"])][int(hit["index"])])
	}


func _score() -> float:
	var total := 0.0
	for run in _runs:
		run.update(INF)
		for g in run.grades:
			total += HllRhythmJudge.GRADE_VALUE[g]
	return total / maxf(1.0, float(_chart.size()))
