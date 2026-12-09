class_name HllMusicLibrary
extends RefCounted
## The music of the game, read from assets/audio/music/tracks.json: which tracks exist, their
## tempo, loop points and beatmaps, and which track plays where (D270).
##
## A cue names a place in the game ("menu", "night", "ending"). `track_for_cue` turns a cue
## into a track id; the day cue depends on the age stage of the party. Fights have their own
## lookups: a boss has its own track, a minion gets one of the three minion tracks by its id,
## so the same minion always sounds the same.

const PATH := "res://assets/audio/music/tracks.json"
const DIR := "res://assets/audio/music/"
const BEATMAP_DIR := "res://assets/audio/"
const FALLBACK_BPM := 120.0

## The age stage ids in order (HllStageNames) and the day track of each.
const DAY_BY_STAGE: Array[StringName] = [
	&"day_theme", &"day_toddler", &"day_kid", &"day_teen", &"day_adult"
]
const CUES: Dictionary = {
	&"menu": &"menu_theme",
	&"lobby": &"menu_theme",
	&"shop": &"shop_theme",
	&"night": &"night_theme",
	&"bedtime": &"bedtime_theme",
	&"results": &"results_theme",
	&"ending": &"ending_theme",
	&"epilogue": &"epilogue_theme",
	&"handoff": &"handoff_theme",
}
const MINION_TRACKS: Array[StringName] = [&"battle_01", &"battle_02", &"battle_03"]
const MINION_FIXED: Dictionary = {&"sock_monster": &"battle_01", &"haunted_mobile": &"battle_02"}
const BOSS_PREFIX := "boss_"

static var _entries: Dictionary = {}
static var _loaded: bool = false


## Every track entry by id, as written in tracks.json.
static func entries() -> Dictionary:
	if not _loaded:
		_load()
	return _entries


## Track ids in file order.
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: Variant in entries():
		out.append(StringName(id))
	return out


static func has(id: StringName) -> bool:
	return entries().has(String(id))


static func entry(id: StringName) -> Dictionary:
	return entries().get(String(id), {})


static func bpm(id: StringName) -> float:
	return float(entry(id).get("bpm", FALLBACK_BPM))


static func file_path(id: StringName) -> String:
	return DIR + String(entry(id).get("file", String(id) + ".ogg"))


static func loop_start(id: StringName) -> float:
	return float(entry(id).get("loop_start", 0.0))


static func loop_end(id: StringName) -> float:
	return float(entry(id).get("loop_end", 0.0))


## True for a track that has a beatmap (a fight track).
static func is_battle(id: StringName) -> bool:
	return String(entry(id).get("kind", "")) == "battle"


## The res:// path of the beatmap of a fight track, or "" when it has none.
static func beatmap_path(id: StringName) -> String:
	var path := String(entry(id).get("beatmap", ""))
	return path


## The track a cue plays. `stage` is the youngest age stage of the party (0 baby .. 4 adult)
## and only matters for the day cue.
static func track_for_cue(cue: StringName, stage: int = 0) -> StringName:
	if cue == &"day":
		return DAY_BY_STAGE[clampi(stage, 0, DAY_BY_STAGE.size() - 1)]
	return CUES.get(cue, &"")


static func boss_track(boss_id: StringName) -> StringName:
	var id := StringName(BOSS_PREFIX + String(boss_id))
	return id if has(id) else &""


## The track of a minion fight: fixed for the hand-made minions, else picked from its id.
static func minion_track(enemy_id: StringName) -> StringName:
	if MINION_FIXED.has(enemy_id):
		return MINION_FIXED[enemy_id]
	return MINION_TRACKS[int(fnv(String(enemy_id)) % MINION_TRACKS.size())]


## The track of a fight against `enemy_id`: the boss's own, or a minion track.
static func fight_track(enemy_id: StringName) -> StringName:
	var boss := boss_track(enemy_id)
	return boss if boss != &"" else minion_track(enemy_id)


## Every id a game screen, stage or fight can ask for, so a test can check all resolve.
static func all_cues() -> Array[StringName]:
	var out: Array[StringName] = [&"day"]
	for cue: StringName in CUES:
		out.append(cue)
	return out


## Problems in the library: a missing field, a file that is not there, a bad loop.
static func check() -> Array[String]:
	var problems: Array[String] = []
	if entries().is_empty():
		problems.append("music: no tracks in %s" % PATH)
	for id in ids():
		var e := entry(id)
		for field in ["file", "bpm", "loop_start", "loop_end", "length_beats", "use"]:
			if not e.has(field):
				problems.append("music: %s has no %s" % [id, field])
		if float(e.get("bpm", 0.0)) <= 0.0:
			problems.append("music: %s bpm must be positive" % id)
		if float(e.get("loop_end", 0.0)) <= float(e.get("loop_start", 0.0)):
			problems.append("music: %s loop_end must come after loop_start" % id)
		if not ResourceLoader.exists(file_path(id)):
			problems.append("music: %s file is missing: %s" % [id, file_path(id)])
		if is_battle(id) and not FileAccess.file_exists(beatmap_path(id)):
			problems.append("music: %s beatmap is missing" % id)
	return problems


static func fnv(text: String) -> int:
	var h: int = 2166136261
	for byte in text.to_utf8_buffer():
		h = ((h ^ int(byte)) * 16777619) & 0xFFFFFFFF
	return h


static func _load() -> void:
	_loaded = true
	_entries = {}
	if not FileAccess.file_exists(PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary:
		return
	for item: Variant in (parsed as Dictionary).get("tracks", []):
		if item is Dictionary and (item as Dictionary).has("id"):
			_entries[String((item as Dictionary)["id"])] = item
