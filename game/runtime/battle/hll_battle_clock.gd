class_name HllBattleClock
extends Node
## The chart clock. Plays res://assets/audio/music/battle_01.(ogg|wav) when it
## exists, otherwise ticks a 120 BPM metronome with a synth click. Time is
## measured from start() in seconds; the music, when present, starts with it.

signal beat_ticked(beat: int)

const BPM := 120.0
const MUSIC_PATHS: Array[String] = [
	"res://assets/audio/music/battle_01.ogg",
	"res://assets/audio/music/battle_01.wav",
]

var _music: AudioStreamPlayer
var _click: AudioStreamPlayer
var _accent: AudioStreamWAV
var _soft: AudioStreamWAV
var _has_music: bool = false
var _running: bool = false
var _start_usec: int = 0
var _last_beat: int = -1


static func seconds_per_beat() -> float:
	return 60.0 / BPM


func _ready() -> void:
	_music = AudioStreamPlayer.new()
	_click = AudioStreamPlayer.new()
	add_child(_music)
	add_child(_click)
	_accent = HllSynth.tone(1320.0, 0.06, 0.45, 9.0)
	_soft = HllSynth.tone(880.0, 0.05, 0.3, 9.0)
	for path in MUSIC_PATHS:
		if ResourceLoader.exists(path):
			_music.stream = load(path)
			_has_music = true
			break


func uses_music() -> bool:
	return _has_music


func start() -> void:
	_running = true
	_last_beat = -1
	_start_usec = Time.get_ticks_usec()
	if _has_music:
		_music.play()


func stop() -> void:
	_running = false
	_music.stop()


func now() -> float:
	var elapsed := (Time.get_ticks_usec() - _start_usec) / 1000000.0
	if _has_music:
		elapsed -= AudioServer.get_output_latency()
	return elapsed


func _process(_delta: float) -> void:
	if not _running:
		return
	var beat := floori(now() / seconds_per_beat())
	if beat > _last_beat and beat >= 0:
		_last_beat = beat
		beat_ticked.emit(beat)
		if not _has_music:
			_click.stream = _accent if beat % 4 == 0 else _soft
			_click.play()
