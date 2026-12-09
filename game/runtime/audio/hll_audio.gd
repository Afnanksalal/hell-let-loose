class_name HllAudio
extends Node
## Plays sound effects and music. The integrator registers this script as an
## autoload named "Audio"; the demo scene adds its own instance.
##
## Sound effects use a fixed pool of voices so a burst of hits never allocates.
## Music uses two players that crossfade. Music position is latency-corrected so
## rhythm code can judge input against it.

signal music_started(id: StringName)
signal music_stopped

const BUS_MUSIC := &"Music"
const BUS_SFX := &"SFX"
const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const VOICE_COUNT := 16
const SILENT_DB := -80.0

const SFX_IDS: Array[StringName] = [
	&"ui_click",
	&"ui_confirm",
	&"note_hit_perfect",
	&"note_hit_good",
	&"note_hit_ok",
	&"note_miss",
	&"hit_light",
	&"hit_heavy",
	&"crit",
	&"heal",
	&"status_apply",
	&"baby_giggle",
	&"baby_cry",
	&"vase_wobble",
	&"vase_crash",
	&"dog_bark",
	&"cookie_crunch",
	&"footstep_soft",
	&"parent_alert",
	&"victory_sting",
	&"defeat_sting",
	&"phase_whoosh",
	&"diaper_splat",
	&"toot",
	&"unlock",
	&"craft_hammer",
	&"craft_success",
	&"craft_fail",
	&"boss_telegraph",
	&"boss_surge",
	&"boss_phase",
	&"boss_weak_open",
	&"boss_defeat",
	&"fight_rhythm_start",
	&"fight_rhythm_hit",
	&"fight_chord_start",
	&"fight_chord_hit",
	&"fight_crawl_start",
	&"fight_crawl_hit",
	&"fight_dodge_start",
	&"fight_dodge_hit",
	&"fight_mash_start",
	&"fight_mash_hit",
	&"fight_needle_start",
	&"fight_needle_hit",
	&"fight_simon_start",
	&"fight_simon_hit",
	&"fight_throw_start",
	&"fight_throw_hit",
]
## id -> number of round-robin takes (`<id>_1.ogg` ...); written by sfx_build.py.
const SFX_TABLE := "res://assets/audio/sfx/sfx.json"

## Current duck on the Music bus in dB (0 = none). The bus volume is the player's chosen
## volume (HllSettings) plus this offset, so ducking never overwrites the setting.
static var music_duck_db: float = 0.0
static var _variant_table: Dictionary = {}

var current_music: StringName = &""
## The youngest age stage of the party (0 baby .. 4 adult): it picks the day track.
var stage_index: int = 0

var _pin_until_msec: int = 0
var _pending: Dictionary = {}

var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _music_players: Array[AudioStreamPlayer] = []
var _active_music := 0
var _sfx_cache: Dictionary = {}
var _sfx_last: Dictionary = {}
var _music_cache: Dictionary = {}
var _fade_tweens: Array[Tween] = [null, null]
var _duck_tween: Tween


## Lets go of every stream the players and the caches hold, so none is still in use at exit.
func _exit_tree() -> void:
	for player in _voices + _music_players:
		player.stop()
		player.stream = null
	_sfx_cache.clear()
	_music_cache.clear()


func _ready() -> void:
	ensure_buses()
	for i in VOICE_COUNT:
		var voice := AudioStreamPlayer.new()
		voice.bus = BUS_SFX
		voice.name = "Voice%d" % i
		add_child(voice)
		_voices.append(voice)
	for i in 2:
		var player := AudioStreamPlayer.new()
		player.bus = BUS_MUSIC
		player.volume_db = SILENT_DB
		player.name = "Music%d" % i
		add_child(player)
		_music_players.append(player)
	set_process(false)


## Creates the Music and SFX buses (sending to Master) when they do not exist.
static func ensure_buses() -> void:
	for bus_name: StringName in [BUS_MUSIC, BUS_SFX]:
		if AudioServer.get_bus_index(bus_name) != -1:
			continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, &"Master")


static func seconds_to_beats(seconds: float, bpm: float) -> float:
	return seconds * bpm / 60.0


static func beats_to_seconds(beats: float, bpm: float) -> float:
	return beats * 60.0 / bpm


## Position inside the current beat, 0.0 at the beat and approaching 1.0.
static func beat_phase(beats: float) -> float:
	return beats - floorf(beats)


static func bar_of(beats: float, beats_per_bar: int = 4) -> int:
	return int(floorf(beats / float(beats_per_bar)))


## Plays a sound effect by id. Returns false if the id is unknown. Ids with a round-robin
## set rotate through their takes (never the same take twice in a row), and every play
## also nudges the pitch by up to `pitch_jitter`.
func play_sfx(id: StringName, pitch_jitter: float = 0.05) -> bool:
	var stream := _get_sfx(id)
	if stream == null or _voices.is_empty():
		return false
	var voice := _take_voice()
	voice.stream = stream
	voice.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	voice.volume_db = 0.0
	voice.play()
	return true


## Every music track id of tracks.json.
static func music_ids() -> Array[StringName]:
	return HllMusicLibrary.ids()


## Plays the track of a cue ("menu", "day", "night", "bedtime", "results", "shop", "ending",
## "epilogue", "handoff"), crossfading. While a track is pinned (`pin_music`) the change waits
## for the pin to run out. Returns false for a cue without a track.
func play_cue(cue: StringName, crossfade_sec: float = 0.8) -> bool:
	var id := HllMusicLibrary.track_for_cue(cue, stage_index)
	if id == &"" or not HllMusicLibrary.has(id):
		return false
	return request_music(id, crossfade_sec)


## Plays a track unless one is pinned; then it plays when the pin ends.
func request_music(id: StringName, crossfade_sec: float = 0.8) -> bool:
	if Time.get_ticks_msec() < _pin_until_msec and current_music != id:
		_pending = {"id": id, "fade": crossfade_sec}
		set_process(true)
		return true
	_pending = {}
	return play_music(id, crossfade_sec)


## Keeps the current track playing for `seconds`: cue changes made meanwhile wait.
func pin_music(seconds: float) -> void:
	_pin_until_msec = Time.get_ticks_msec() + int(seconds * 1000.0)
	set_process(true)


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() < _pin_until_msec:
		return
	if not _pending.is_empty():
		var pending := _pending
		_pending = {}
		play_music(StringName(pending["id"]), float(pending["fade"]))
	set_process(false)


## Every file path of a sound effect: one, or its round-robin takes in order.
static func sfx_paths(id: StringName) -> Array[String]:
	var out: Array[String] = []
	var count := int(_sfx_variants().get(String(id), 1))
	if count <= 1:
		out.append(SFX_DIR + String(id) + ".ogg")
	else:
		for n in count:
			out.append(SFX_DIR + "%s_%d.ogg" % [id, n + 1])
	return out


static func _sfx_variants() -> Dictionary:
	if _variant_table.is_empty():
		var file := FileAccess.open(SFX_TABLE, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			if parsed is Dictionary and (parsed as Dictionary).get("variants") is Dictionary:
				_variant_table = parsed["variants"]
	return _variant_table


## Starts a looping music track, crossfading from whatever is playing.
func play_music(id: StringName, crossfade_sec: float = 0.8) -> bool:
	if id == current_music and is_music_playing():
		return true
	var stream := _get_music(id)
	if stream == null or _music_players.is_empty():
		return false
	var old := _music_players[_active_music]
	_active_music = 1 - _active_music
	var fresh := _music_players[_active_music]
	fresh.stream = stream
	fresh.volume_db = SILENT_DB if crossfade_sec > 0.0 else 0.0
	fresh.play()
	_fade(_active_music, 0.0, crossfade_sec)
	if old.playing:
		_fade(1 - _active_music, SILENT_DB, crossfade_sec, true)
	current_music = id
	music_started.emit(id)
	return true


func stop_music(fade_sec: float = 0.4) -> void:
	if not is_music_playing():
		return
	_fade(_active_music, SILENT_DB, fade_sec, true)
	current_music = &""
	music_stopped.emit()


func is_music_playing() -> bool:
	return not _music_players.is_empty() and _music_players[_active_music].playing


## Seconds into the current track, corrected for mix chunk time and output
## latency so it matches what the player hears.
func get_music_position_sec() -> float:
	if not is_music_playing():
		return 0.0
	var player := _music_players[_active_music]
	var pos := player.get_playback_position()
	pos += AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return maxf(pos, 0.0)


## Length in seconds of the current track, so a looping position can be unwrapped.
func get_music_length_sec() -> float:
	var player := _music_players[_active_music]
	if player.stream == null:
		return 0.0
	return player.stream.get_length()


## Beats into the current track, from the tempo recorded in tracks.json.
func get_music_position_beats() -> float:
	return seconds_to_beats(get_music_position_sec(), get_music_bpm())


func get_music_bpm() -> float:
	return HllMusicLibrary.bpm(current_music)


## Lowers the Music bus, for dialogue, narration or the day/night switch.
func duck_music(amount_db: float = -9.0, fade_sec: float = 0.25) -> void:
	_tween_bus_volume(amount_db, fade_sec)


func unduck_music(fade_sec: float = 0.6) -> void:
	_tween_bus_volume(0.0, fade_sec)


## Day/night helper: swaps the theme while the music dips and recovers.
func switch_day_night(is_night: bool, crossfade_sec: float = 1.2, cue: StringName = &"") -> void:
	if cue == &"":
		cue = &"night" if is_night else &"day"
	play_cue(cue, crossfade_sec)
	if AudioServer.get_bus_index(BUS_MUSIC) == -1:
		return
	if _duck_tween != null:
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_music_bus_db, music_duck_db, -12.0, 0.2)
	_duck_tween.tween_method(_set_music_bus_db, -12.0, 0.0, crossfade_sec)


func _get_sfx(id: StringName) -> AudioStream:
	if not _sfx_cache.has(id):
		var takes: Array[AudioStream] = []
		for path in sfx_paths(id):
			var stream := _load_stream(path, false)
			if stream != null:
				takes.append(stream)
		_sfx_cache[id] = takes
	var pool: Array[AudioStream] = _sfx_cache[id]
	if pool.is_empty():
		return null
	if pool.size() == 1:
		return pool[0]
	var last := int(_sfx_last.get(id, -1))
	var pick := randi() % (pool.size() - 1)
	if pick >= last and last >= 0:
		pick += 1
	_sfx_last[id] = pick
	return pool[pick]


func _get_music(id: StringName) -> AudioStream:
	if not _music_cache.has(id):
		_music_cache[id] = _load_music(id)
	return _music_cache[id]


func _load_music(id: StringName) -> AudioStream:
	if not HllMusicLibrary.has(id):
		push_warning("HllAudio: unknown music track %s" % id)
		return null
	var path := HllMusicLibrary.file_path(id)
	if not ResourceLoader.exists(path):
		push_warning("HllAudio: missing audio file %s" % path)
		return null
	var stream: AudioStream = load(path)
	var ogg := stream as AudioStreamOggVorbis
	if ogg != null:
		ogg = ogg.duplicate() as AudioStreamOggVorbis
		ogg.loop = true
		ogg.loop_offset = HllMusicLibrary.loop_start(id)
		return ogg
	return _load_stream(path, true)


func _load_stream(path: String, looped: bool) -> AudioStream:
	if not ResourceLoader.exists(path):
		push_warning("HllAudio: missing audio file %s" % path)
		return null
	var stream: AudioStream = load(path)
	var wav := stream as AudioStreamWAV
	if looped and wav != null:
		wav = wav.duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = wav.data.size() / 4  # 16-bit stereo: 4 bytes per frame
		return wav
	return stream


func _take_voice() -> AudioStreamPlayer:
	for voice in _voices:
		if not voice.playing:
			return voice
	var stolen := _voices[_next_voice]  # all busy: reuse the oldest in rotation
	_next_voice = (_next_voice + 1) % _voices.size()
	return stolen


func _fade(index: int, to_db: float, seconds: float, stop_after: bool = false) -> void:
	var player := _music_players[index]
	if _fade_tweens[index] != null:
		_fade_tweens[index].kill()
	if seconds <= 0.0:
		player.volume_db = to_db
		if stop_after:
			player.stop()
		return
	var tween := create_tween()
	_fade_tweens[index] = tween
	tween.tween_property(player, "volume_db", to_db, seconds)
	if stop_after:
		tween.tween_callback(player.stop)


func _tween_bus_volume(to_db: float, seconds: float) -> void:
	if AudioServer.get_bus_index(BUS_MUSIC) == -1:
		return
	if _duck_tween != null:
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_music_bus_db, music_duck_db, to_db, maxf(seconds, 0.001))


func _set_music_bus_db(duck_db: float) -> void:
	music_duck_db = duck_db
	var bus := AudioServer.get_bus_index(BUS_MUSIC)
	if bus != -1:
		AudioServer.set_bus_volume_db(bus, HllSettings.music_bus_db())
