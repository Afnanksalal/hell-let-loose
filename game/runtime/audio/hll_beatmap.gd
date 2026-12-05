class_name HllBeatmap
extends RefCounted
## A battle chart set loaded from JSON. Charts are data: a list of
## {beat, lane} dictionaries per difficulty, with beats counted from 0 at the
## first downbeat of the track.

const LANE_COUNT := 4
const DIFFICULTIES: Array[StringName] = [&"easy", &"normal", &"hard"]

var bpm: float = 0.0
var beats_per_bar: int = 4
var offset_sec: float = 0.0
var length_beats: float = 0.0
var charts: Dictionary = {}


## Loads and parses a beatmap file. Returns null if the file is missing or not
## a JSON object. Call validate() for content errors.
static func load_from(path: String) -> HllBeatmap:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return null
	return from_dict(parsed)


static func from_dict(data: Dictionary) -> HllBeatmap:
	var map := HllBeatmap.new()
	map.bpm = float(data.get("bpm", 0.0))
	map.beats_per_bar = int(data.get("beats_per_bar", 4))
	map.offset_sec = float(data.get("offset_sec", 0.0))
	map.length_beats = float(data.get("length_beats", 0.0))
	var raw_charts: Variant = data.get("charts", {})
	if raw_charts is Dictionary:
		map.charts = raw_charts
	return map


## Returns a list of problems. An empty list means the beatmap is valid.
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if bpm <= 0.0:
		errors.append("bpm must be positive")
	if beats_per_bar < 1:
		errors.append("beats_per_bar must be at least 1")
	if length_beats <= 0.0:
		errors.append("length_beats must be positive")
	for difficulty in DIFFICULTIES:
		if not charts.has(String(difficulty)):
			errors.append("missing chart: %s" % difficulty)
			continue
		errors.append_array(_validate_chart(String(difficulty)))
	return errors


## The notes of one difficulty as {beat: float, lane: int} dictionaries.
func get_chart(difficulty: StringName) -> Array:
	var chart: Variant = charts.get(String(difficulty), [])
	return chart if chart is Array else []


func beat_to_sec(beat: float) -> float:
	return offset_sec + beat * 60.0 / bpm


func sec_to_beat(sec: float) -> float:
	return (sec - offset_sec) * bpm / 60.0


func _validate_chart(difficulty: String) -> PackedStringArray:
	var errors := PackedStringArray()
	var chart: Variant = charts[difficulty]
	if not chart is Array or (chart as Array).is_empty():
		errors.append("%s: chart must be a non-empty array" % difficulty)
		return errors
	var seen := {}
	var last_beat := -1.0
	for note: Variant in chart:
		if not note is Dictionary or not note.has("beat") or not note.has("lane"):
			errors.append("%s: note needs beat and lane" % difficulty)
			continue
		var beat := float(note["beat"])
		var lane := int(note["lane"])
		if lane < 0 or lane >= LANE_COUNT:
			errors.append("%s: lane %d out of range at beat %s" % [difficulty, lane, beat])
		if beat < 0.0 or beat >= length_beats:
			errors.append("%s: beat %s outside the track" % [difficulty, beat])
		if beat < last_beat:
			errors.append("%s: notes not sorted at beat %s" % [difficulty, beat])
		if seen.has([beat, lane]):
			errors.append("%s: duplicate note at beat %s lane %d" % [difficulty, beat, lane])
		seen[[beat, lane]] = true
		last_beat = beat
	return errors
