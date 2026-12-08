class_name HllRhythmJudge
extends RefCounted
## Pure timing judge. Times are in seconds. No nodes, no clock.

enum Grade { MISS, OK, GOOD, PERFECT }

const PERFECT_SEC := 0.045
const GOOD_SEC := 0.090
const OK_SEC := 0.140
const GRADE_VALUE: Array[float] = [0.0, 0.4, 0.75, 1.0]
## A crit needs a full combo where at least this share of notes are perfect.
const CRIT_PERFECT_RATIO := 0.75


static func grade_for_delta(delta_sec: float) -> Grade:
	var d := absf(delta_sec)
	if d <= PERFECT_SEC:
		return Grade.PERFECT
	if d <= GOOD_SEC:
		return Grade.GOOD
	if d <= OK_SEC:
		return Grade.OK
	return Grade.MISS


static func grade_name(grade: int) -> String:
	return ["MISS", "OK", "GOOD", "PERFECT"][grade]


static func accuracy_of(grades: Array) -> float:
	if grades.is_empty():
		return 0.0
	var total := 0.0
	for g: int in grades:
		total += GRADE_VALUE[g]
	return total / grades.size()


## grades -> {accuracy, max_combo, full_combo, perfect_count, crit, grades}
static func summarize(grades: Array) -> Dictionary:
	var combo := 0
	var best := 0
	var perfects := 0
	var misses := 0
	for g: int in grades:
		if g == Grade.MISS:
			misses += 1
			combo = 0
			continue
		combo += 1
		best = maxi(best, combo)
		if g == Grade.PERFECT:
			perfects += 1
	var full := not grades.is_empty() and misses == 0
	var crit := full and float(perfects) / grades.size() >= CRIT_PERFECT_RATIO
	return {
		"accuracy": accuracy_of(grades),
		"max_combo": best,
		"full_combo": full,
		"perfect_count": perfects,
		"crit": crit,
		"grades": grades.duplicate(),
	}


## Matches each note to the closest unused hit (same lane when lanes are given).
static func judge_chart(
	note_times: Array, hit_times: Array, note_lanes: Array = [], hit_lanes: Array = []
) -> Dictionary:
	var used: Array[bool] = []
	used.resize(hit_times.size())
	used.fill(false)
	var grades: Array[int] = []
	for i in note_times.size():
		var best := -1
		var best_d := OK_SEC + 0.000001
		for j in hit_times.size():
			if used[j]:
				continue
			if not note_lanes.is_empty() and note_lanes[i] != hit_lanes[j]:
				continue
			var d := absf(float(hit_times[j]) - float(note_times[i]))
			if d < best_d:
				best_d = d
				best = j
		if best < 0:
			grades.append(Grade.MISS)
		else:
			used[best] = true
			grades.append(grade_for_delta(best_d))
	return summarize(grades)
