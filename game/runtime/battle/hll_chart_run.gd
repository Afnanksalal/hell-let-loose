class_name HllChartRun
extends RefCounted
## Live judging of one chart. Feed it lane presses and the clock time.

const PENDING := -1

var times: Array[float] = []
var lanes: Array[int] = []
var grades: Array[int] = []
## Chart time each note was settled at (press time, or the miss deadline).
var settled_at: Array[float] = []
var combo: int = 0
var max_combo: int = 0


func _init(chart: Array = [], seconds_per_beat: float = 0.5, lead_in_beats: float = 0.0) -> void:
	var notes: Array = chart.duplicate()
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["beat"] < b["beat"])
	for note: Dictionary in notes:
		times.append((lead_in_beats + float(note["beat"])) * seconds_per_beat)
		lanes.append(int(note["lane"]))
		grades.append(PENDING)
		settled_at.append(0.0)


## Returns {} when the press hit nothing, else {index, grade, delta}.
func press(lane: int, at: float) -> Dictionary:
	for i in times.size():
		if grades[i] != PENDING or lanes[i] != lane:
			continue
		var delta := at - times[i]
		if delta < -HllRhythmJudge.OK_SEC:
			return {}
		if delta > HllRhythmJudge.OK_SEC:
			continue
		var grade := HllRhythmJudge.grade_for_delta(delta)
		_settle(i, grade, at)
		return {"index": i, "grade": grade, "delta": delta}
	return {}


## Marks notes the clock has passed as missed. Returns their indices.
func update(at: float) -> Array[int]:
	var missed: Array[int] = []
	for i in times.size():
		if grades[i] == PENDING and at - times[i] > HllRhythmJudge.OK_SEC:
			_settle(i, HllRhythmJudge.Grade.MISS, times[i] + HllRhythmJudge.OK_SEC)
			missed.append(i)
	return missed


func is_finished() -> bool:
	return not grades.has(PENDING)


func last_note_time() -> float:
	return 0.0 if times.is_empty() else times[times.size() - 1]


func result() -> Dictionary:
	var final: Array[int] = []
	for g in grades:
		final.append(HllRhythmJudge.Grade.MISS if g == PENDING else g)
	return HllRhythmJudge.summarize(final)


func _settle(index: int, grade: int, at: float) -> void:
	grades[index] = grade
	settled_at[index] = at
	if grade == HllRhythmJudge.Grade.MISS:
		combo = 0
	else:
		combo += 1
		max_combo = maxi(max_combo, combo)


## One entry per note in chart order, as HllSession.validate_score expects:
## {"t": seconds, "w": weight 0..1}. Times are forced to strictly increase.
func hit_log() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var last := -1.0
	for i in times.size():
		var grade: int = HllRhythmJudge.Grade.MISS if grades[i] == PENDING else grades[i]
		var t := maxf(settled_at[i], last + 0.0001)
		t = maxf(t, 0.0)
		last = t
		entries.append({"t": t, "w": HllRhythmJudge.GRADE_VALUE[grade]})
	return entries
