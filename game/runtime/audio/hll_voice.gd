class_name HllVoice
extends Node
## Voices the game: the narrator and grown-ups speak recorded lines, generated lines get a
## short bark, babies babble. Registered as the autoload "Voice".
##
## Everything comes from `assets/audio/voice/manifest.json` (built by
## `assets/audio/source/voice_build.py`). Lines are found by their text, so a line reaches
## its recording whichever system wrote it (storylet, narration cue sent over the network,
## variety grammar, boss bark). A fixed sentence inside a templated line is still voiced; the
## filled-in parts stay subtitle-only. See docs/audio/voice-system.md.
##
## Lip-sync: `line_started` carries the clip's viseme list `[[t_seconds, mouth], ...]` with
## mouth one of MOUTHS, and `mouth_changed` fires live as playback crosses each frame. A rig
## that only wants the list calls `HllRig.lip_sync(visemes)` from `line_started`.

## A clip starts. `visemes` is [[t_seconds, mouth_frame], ...]; mouth_frame is a String.
signal line_started(speaker: StringName, clip: String, visemes: Array)
## The speaking mouth changed (live, during playback).
signal mouth_changed(speaker: StringName, mouth: StringName)
signal line_finished(speaker: StringName, clip: String)
## The whole queue played out or was stopped.
signal queue_finished

const MANIFEST_PATH := "res://assets/audio/voice/manifest.json"
const BUS_VOICE := &"Voice"
const MOUTHS: Array[StringName] = [&"closed", &"open", &"o", &"wide", &"smile", &"frown"]
## Music duck while anyone speaks.
const DUCK_DB := -10.0
## A line plays its recordings when they cover at least this share of its letters; below
## that a bark plays and the subtitle carries the words.
const MIN_COVERAGE := 0.5
## Grown-up packs and who may speak them.
const GROUP_SPEAKERS := {
	&"narrator": [&"narrator"],
	&"parents": [&"mum", &"dad"],
	&"neighbours": [&"neighbour_a", &"neighbour_b"],
	&"bosses": [&"boss_generic"],
	&"elders": [&"elder_gran", &"elder_gramps"],
}
const BABY_VOICES: Array[StringName] = [&"baby_a", &"baby_b", &"baby_c", &"baby_d"]
## Line tone (HllLinePack.TONES) -> bark situation.
const TONE_BARK := {
	"dry": &"reaction",
	"sleepy": &"reaction",
	"smug": &"laugh",
	"giddy": &"laugh",
	"dramatic": &"alarm",
	"worried": &"alarm",
	"gross": &"alarm",
}
## Line tone -> baby babble emotion.
const TONE_BABBLE := {
	"dry": &"sneaky",
	"smug": &"sneaky",
	"giddy": &"giggle",
	"gross": &"giggle",
	"dramatic": &"battle_cry",
	"worried": &"scared",
	"sleepy": &"happy",
}
const BABBLE_EMOTIONS: Array[StringName] = [
	&"happy", &"sneaky", &"scared", &"battle_cry", &"hurt", &"victory", &"giggle", &"cry"
]

static var _manifest: Dictionary = {}
static var _index: Dictionary = {}
static var _norm_strip: RegEx
static var _norm_space: RegEx
static var _bbcode: RegEx

## Clips waiting: {"clip", "speaker"}.
var queue: Array[Dictionary] = []
var current: Dictionary = {}
var player: AudioStreamPlayer
## False in a headless run (simulations, CI) so batch campaigns never load or queue audio.
## Tests that check playback set it true.
var active: bool = DisplayServer.get_name() != "headless"

var _visemes: Array = []
var _viseme_at := 0
var _ducked := false
var _round_robin: Dictionary = {}
var _streams: Dictionary = {}


func _ready() -> void:
	ensure_bus()
	player = AudioStreamPlayer.new()
	player.name = "VoicePlayer"
	player.bus = BUS_VOICE
	add_child(player)
	player.finished.connect(_on_finished)
	set_process(false)


func _exit_tree() -> void:
	stop()
	_streams.clear()
	if player != null:
		player.stream = null


## The autoload, or null outside a running game (logic tests that use no tree).
static func get_voice() -> HllVoice:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null("Voice") as HllVoice


## Creates the Voice bus (sending to Master) when it does not exist.
static func ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS_VOICE) != -1:
		return
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, BUS_VOICE)
	AudioServer.set_bus_send(index, &"Master")


static func manifest() -> Dictionary:
	if _manifest.is_empty():
		var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
		if file == null:
			return {}
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		if parsed is Dictionary:
			_manifest = parsed
	return _manifest


## The matching key the build script uses: no markup, lower case, letters, digits, spaces.
static func normalize(text: String) -> String:
	if _norm_strip == null:
		_bbcode = RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]")
		_norm_strip = RegEx.create_from_string("[^a-z0-9 ]+")
		_norm_space = RegEx.create_from_string("\\s+")
	var out := _bbcode.sub(text, "", true).to_lower().replace("'", "").replace("’", "")
	out = _norm_space.sub(out, " ", true)
	out = _norm_strip.sub(out, " ", true)
	return _norm_space.sub(out, " ", true).strip_edges()


## res:// path of a clip id, e.g. "narrator/the_vase_ab12cd34".
static func clip_path(clip: String) -> String:
	return String(manifest().get("root", "res://assets/audio/voice/")) + clip + ".ogg"


## The viseme list of a clip: [[t_seconds, mouth_frame], ...]. Empty when it has none.
static func visemes_for(clip: String) -> Array:
	var path := String(manifest().get("root", "res://assets/audio/voice/")) + clip + ".json"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary and (parsed as Dictionary).get("frames") is Array:
		return parsed["frames"]
	return []


## Which pack group a speaker id belongs to: pack ids, cast ids and boss ids all work.
static func group_of(speaker: StringName) -> StringName:
	var s := String(speaker)
	if GROUP_SPEAKERS.has(speaker):
		return speaker
	if s in ["mum", "dad", "parent"]:
		return &"parents"
	if s.begins_with("neighbour"):
		return &"neighbours"
	if s.begins_with("elder"):
		return &"elders"
	if s.begins_with("boss_"):
		return speaker if manifest().get("cast", {}).has(s) else &"bosses"
	if s.begins_with("mentor_"):
		return speaker
	if manifest().get("cast", {}).has("boss_" + s):
		return StringName("boss_" + s)
	return speaker


## A stable baby voice for any seed (seat, name hash, identity seed).
static func baby_voice_for(seed: int) -> StringName:
	return BABY_VOICES[absi(seed) % BABY_VOICES.size()]


## Recorded clips for `text`, in reading order: [{"clip", "speaker"}]. Empty when the
## recordings cover less than MIN_COVERAGE of it. `prefer` picks between cast members who
## share a group (mum or dad).
static func clips_for_text(
	text: String, speaker: StringName, prefer: StringName = &""
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var key := normalize(text)
	if key.is_empty():
		return out
	var entries: Array = _group_index(group_of(speaker))
	var taken: Array[Vector2i] = []
	var found: Array[Dictionary] = []
	var covered := 0
	for entry: Dictionary in entries:
		var needle: String = entry["key"]
		var at := key.find(needle)
		while at != -1:
			var span := Vector2i(at, at + needle.length())
			if _free(taken, span) and _word_bounded(key, span):
				taken.append(span)
				covered += needle.length()
				found.append({"at": at, "takes": entry["takes"]})
				break
			at = key.find(needle, at + 1)
	if float(covered) < MIN_COVERAGE * float(key.length()):
		return out
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["at"] < b["at"])
	var who := String(prefer)
	for item in found:
		var takes: Dictionary = item["takes"]
		if who == "" or not takes.has(who):
			who = String(takes.keys()[0])
		out.append({"clip": takes[who], "speaker": StringName(who)})
	return out


static func _free(taken: Array[Vector2i], span: Vector2i) -> bool:
	for t in taken:
		if span.x < t.y and t.x < span.y:
			return false
	return true


static func _word_bounded(key: String, span: Vector2i) -> bool:
	return (
		(span.x == 0 or key[span.x - 1] == " ") and (span.y >= key.length() or key[span.y] == " ")
	)


## Per group: [{"key", "takes": {speaker: clip}}], longest key first.
static func _group_index(group: StringName) -> Array:
	if _index.is_empty():
		var by_group: Dictionary = {}
		var lines: Dictionary = manifest().get("lines", {})
		for line_id: String in lines:
			var line: Dictionary = lines[line_id]
			var g := String(line.get("group", ""))
			var speaker := String(line.get("speaker", ""))
			if not by_group.has(g):
				by_group[g] = {}
			var keys: Dictionary = by_group[g]
			for seg: Dictionary in line.get("segments", []):
				if not seg.has("clip"):
					continue
				var k := String(seg["key"])
				if not keys.has(k):
					keys[k] = {}
				(keys[k] as Dictionary)[speaker] = String(seg["clip"])
		for g: String in by_group:
			var list: Array = []
			var keys: Dictionary = by_group[g]
			for k: String in keys:
				list.append({"key": k, "takes": keys[k]})
			list.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool:
					return String(a["key"]).length() > String(b["key"]).length()
			)
			_index[g] = list
	return _index.get(String(group), [])


## Says `text` as `speaker` (a pack id, cast id or boss id). Recorded lines play their
## clips; generated lines play a bark (grown-ups, bosses) or babble (babies) or a bark
## sound (dog). Returns how many clips were queued. `interrupt` cuts off whoever is talking.
func speak_text(
	text: String,
	speaker: StringName,
	tone: String = "",
	prefer: StringName = &"",
	interrupt: bool = true
) -> int:
	var group := group_of(speaker)
	if group == &"babies":
		return (
			1
			if babble(baby_voice_for(hash(text)), TONE_BABBLE.get(tone, &"happy"), interrupt)
			else 0
		)
	if group == &"dog":
		var audio := get_node_or_null("/root/Audio") as HllAudio
		return 1 if audio != null and audio.play_sfx(&"dog_bark") else 0
	var who := _who(group, text, prefer)
	var clips := clips_for_text(text, group, who)
	if clips.is_empty():
		var barker := who
		if barker == &"":
			var speakers: Array = GROUP_SPEAKERS.get(group, [group])
			barker = speakers[0]
		return 1 if bark(barker, TONE_BARK.get(tone, &"reaction"), interrupt) else 0
	if interrupt:
		stop()
	for c in clips:
		queue.append(c)
	_pump()
	return clips.size()


## Plays a sequence of {"text", "speaker", "tone"?, "prefer"?} parts, one after another
## (the story bubble's narration, echo and aside; an epilogue). Recorded parts play in order;
## parts with no recording stay subtitle-only, and a single bark stands in only when nothing
## in the plan is recorded. Returns the clips queued.
func speak_plan(parts: Array, interrupt: bool = true) -> int:
	if interrupt:
		stop()
	var total := 0
	var stand_in: Dictionary = {}
	for part: Dictionary in parts:
		var text := String(part.get("text", ""))
		var speaker := StringName(part.get("speaker", &"narrator"))
		var tone := String(part.get("tone", ""))
		var group := group_of(speaker)
		if group == &"babies" or group == &"dog":
			total += speak_text(text, speaker, tone, &"", false)
			continue
		var clips := clips_for_text(
			text, group, _who(group, text, StringName(part.get("prefer", &"")))
		)
		if clips.is_empty():
			if stand_in.is_empty():
				stand_in = {"text": text, "speaker": speaker, "tone": tone}
			continue
		for c in clips:
			queue.append(c)
		total += clips.size()
	if total == 0 and not stand_in.is_empty():
		total += speak_text(stand_in["text"], stand_in["speaker"], stand_in["tone"], &"", false)
	_pump()
	return total


## Who of a shared group speaks `text` when nobody is asked for: stable per line.
static func _who(group: StringName, text: String, prefer: StringName) -> StringName:
	if prefer != &"":
		return prefer
	if group == &"parents":
		return &"mum" if hash(text) % 2 == 0 else &"dad"
	if group == &"neighbours":
		return &"neighbour_a" if hash(text) % 2 == 0 else &"neighbour_b"
	return &""


## Plays a manifest line by id (e.g. "storylet.ep1_dawn_caught.text"). False when unknown.
func speak_line(line_id: String, interrupt: bool = true) -> bool:
	var line: Dictionary = manifest().get("lines", {}).get(line_id, {})
	if line.is_empty():
		return false
	if interrupt:
		stop()
	for seg: Dictionary in line.get("segments", []):
		if seg.has("clip"):
			queue.append({"clip": String(seg["clip"]), "speaker": StringName(line["speaker"])})
	_pump()
	return true


## A short voiced bark: situation is reaction, greeting, alarm or laugh. Takes rotate.
func bark(speaker: StringName, situation: StringName, interrupt: bool = true) -> bool:
	var takes: Array = manifest().get("barks", {}).get(String(speaker), {}).get(
		String(situation), []
	)
	return _play_take(speaker, takes, interrupt)


## Baby babble: one of BABBLE_EMOTIONS for one of BABY_VOICES. Takes rotate.
func babble(baby: StringName, emotion: StringName, interrupt: bool = true) -> bool:
	var takes: Array = manifest().get("babble", {}).get(String(baby), {}).get(String(emotion), [])
	return _play_take(baby, takes, interrupt)


func stop() -> void:
	var was := not current.is_empty() or not queue.is_empty()
	queue.clear()
	if player != null and player.playing:
		player.stop()
	if not current.is_empty():
		mouth_changed.emit(StringName(current["speaker"]), &"closed")
		line_finished.emit(StringName(current["speaker"]), String(current["clip"]))
	current = {}
	set_process(false)
	_set_duck(false)
	if was:
		queue_finished.emit()


func is_speaking() -> bool:
	return not current.is_empty()


func _play_take(speaker: StringName, takes: Array, interrupt: bool) -> bool:
	if takes.is_empty():
		return false
	var key := str(takes[0])
	var n: int = int(_round_robin.get(key, randi() % takes.size()))
	_round_robin[key] = (n + 1) % takes.size()
	if interrupt:
		stop()
	queue.append({"clip": String(takes[n]), "speaker": speaker})
	_pump()
	return true


func _pump() -> void:
	if not active:
		queue.clear()
		return
	if not current.is_empty() or player == null:
		return
	while not queue.is_empty():
		var next: Dictionary = queue.pop_front()
		var stream := _stream(String(next["clip"]))
		if stream == null:
			continue
		current = next
		_visemes = visemes_for(String(next["clip"]))
		_viseme_at = 0
		player.stream = stream
		player.pitch_scale = 1.0
		_set_duck(true)
		player.play()
		set_process(true)
		line_started.emit(StringName(next["speaker"]), String(next["clip"]), _visemes)
		return
	_set_duck(false)


func _stream(clip: String) -> AudioStream:
	if _streams.has(clip):
		return _streams[clip]
	var path := clip_path(clip)
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	else:
		push_warning("HllVoice: missing clip %s" % path)
	if _streams.size() > 64:
		_streams.clear()
	_streams[clip] = stream
	return stream


func _process(_delta: float) -> void:
	if current.is_empty():
		set_process(false)
		return
	var t := player.get_playback_position() + AudioServer.get_time_since_last_mix()
	while _viseme_at < _visemes.size() and float(_visemes[_viseme_at][0]) <= t:
		mouth_changed.emit(StringName(current["speaker"]), StringName(_visemes[_viseme_at][1]))
		_viseme_at += 1


func _on_finished() -> void:
	if current.is_empty():
		return
	var done := current
	current = {}
	mouth_changed.emit(StringName(done["speaker"]), &"closed")
	line_finished.emit(StringName(done["speaker"]), String(done["clip"]))
	_pump()
	if current.is_empty():
		set_process(false)
		_set_duck(false)
		queue_finished.emit()


## Ducks the Music bus through the Audio autoload while anyone speaks.
func _set_duck(on: bool) -> void:
	# A muted voice (slider at 0) is not heard, so it must not take the music down either.
	if on and HllSettings.voice_volume <= 0.001:
		on = false
	if on == _ducked:
		return
	_ducked = on
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio == null:
		return
	if on:
		audio.duck_music(DUCK_DB, 0.2)
	else:
		audio.unduck_music(0.5)
