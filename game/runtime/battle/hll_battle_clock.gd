class_name HllBattleClock
extends Node
## The chart clock. When the Audio autoload is playing a fight track (a track with a beatmap in
## tracks.json), chart time is the music position, so notes land on the music beats: chart time
## runs at 120 BPM (a beat is half a second, whatever the track), and the clock scales the music
## position by track bpm / 120, so a beat of the chart is a beat of the music. Otherwise it ticks
## a 120 BPM metronome with a synth click. Time is in seconds from the chart's
## own start, which `start()` snaps to the next beat of the track.

signal beat_ticked(beat: int)

const BPM := 120.0
## Gap between "now" and the first beat the chart may start on.
const SNAP_MARGIN_SEC := 0.05

var _audio: HllAudio
var _click: AudioStreamPlayer
var _accent: AudioStreamWAV
var _soft: AudioStreamWAV
var _synced: bool = false
var _running: bool = false
var _start_usec: int = 0
var _last_beat: int = -1
var _anchor: float = 0.0
var _last_pos: float = 0.0
var _loops: int = 0
## Chart seconds per music second: the track bpm over the chart bpm.
var _rate: float = 1.0


static func seconds_per_beat() -> float:
	return 60.0 / BPM


func _ready() -> void:
	_click = AudioStreamPlayer.new()
	add_child(_click)
	_accent = HllSynth.tone(1320.0, 0.06, 0.45, 9.0)
	_soft = HllSynth.tone(880.0, 0.05, 0.3, 9.0)


## True while charts follow the music position.
func uses_music() -> bool:
	return _synced


func start() -> void:
	_audio = get_node_or_null("/root/Audio") as HllAudio
	_synced = (
		_audio != null
		and _audio.is_music_playing()
		and HllMusicLibrary.is_battle(_audio.current_music)
	)
	_running = true
	_last_beat = -1
	_loops = 0
	if _synced:
		_rate = HllMusicLibrary.bpm(_audio.current_music) / BPM
		var music_spb := seconds_per_beat() / _rate
		_last_pos = _audio.get_music_position_sec()
		_anchor = ceilf((_last_pos + SNAP_MARGIN_SEC) / music_spb) * music_spb
	else:
		_start_usec = Time.get_ticks_usec()


func stop() -> void:
	_running = false


func now() -> float:
	if _synced:
		var pos := _audio.get_music_position_sec()
		if pos < _last_pos - 1.0:
			_loops += 1
		_last_pos = pos
		return (pos + float(_loops) * _audio.get_music_length_sec() - _anchor) * _rate
	return float(Time.get_ticks_usec() - _start_usec) / 1000000.0


func _process(_delta: float) -> void:
	if not _running:
		return
	var beat := floori(now() / seconds_per_beat())
	if beat > _last_beat and beat >= 0:
		_last_beat = beat
		beat_ticked.emit(beat)
		if not _synced:
			_click.stream = _accent if beat % 4 == 0 else _soft
			_click.play()
