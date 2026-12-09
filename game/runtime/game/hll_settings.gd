class_name HllSettings
extends RefCounted
## Player settings: music and sound-effect volume, kept in user://settings_v1.cfg and
## applied to the Music and SFX buses (the buses HllAudio creates).

const PATH := "user://settings_v1.cfg"
const DEFAULT_VOLUME := 0.8
const SILENT_DB := -80.0

## Linear 0..1.
static var music_volume: float = DEFAULT_VOLUME
static var sfx_volume: float = DEFAULT_VOLUME
## Spoken lines, barks and babble (the Voice bus). 0 mutes voices; subtitles always show.
static var voice_volume: float = DEFAULT_VOLUME
## One of HllSubtitleStyle.SCALES: how large the narration text in the story bubble is.
static var subtitle_scale: float = 1.0
## Narration text in white on solid black (HllSubtitleStyle).
static var subtitle_high_contrast: bool = false


static func volume_to_db(volume: float) -> float:
	return SILENT_DB if volume <= 0.001 else maxf(linear_to_db(clampf(volume, 0.0, 1.0)), SILENT_DB)


static func load_settings(path: String = PATH) -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	music_volume = clampf(float(file.get_value("audio", "music", DEFAULT_VOLUME)), 0.0, 1.0)
	sfx_volume = clampf(float(file.get_value("audio", "sfx", DEFAULT_VOLUME)), 0.0, 1.0)
	voice_volume = clampf(float(file.get_value("audio", "voice", DEFAULT_VOLUME)), 0.0, 1.0)
	var scale: Variant = file.get_value("accessibility", "subtitle_scale", 1.0)
	subtitle_scale = HllSubtitleStyle.nearest_scale(
		float(scale) if scale is float or scale is int else 1.0
	)
	var contrast: Variant = file.get_value("accessibility", "subtitle_high_contrast", false)
	subtitle_high_contrast = contrast is bool and contrast


static func save_settings(path: String = PATH) -> Error:
	var file := ConfigFile.new()
	file.set_value("audio", "music", music_volume)
	file.set_value("audio", "sfx", sfx_volume)
	file.set_value("audio", "voice", voice_volume)
	file.set_value("accessibility", "subtitle_scale", subtitle_scale)
	file.set_value("accessibility", "subtitle_high_contrast", subtitle_high_contrast)
	return file.save(path)


## Pushes every volume to its bus. Safe to call often.
static func apply() -> void:
	HllAudio.ensure_buses()
	HllVoice.ensure_bus()
	_set_bus(HllAudio.BUS_MUSIC, music_volume)
	_set_bus(HllAudio.BUS_SFX, sfx_volume)
	_set_bus(HllVoice.BUS_VOICE, voice_volume)


## The Music bus level: the chosen volume plus the Audio autoload's current duck.
static func music_bus_db() -> float:
	return maxf(volume_to_db(music_volume) + HllAudio.music_duck_db, SILENT_DB)


static func _set_bus(bus_name: StringName, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	var db := music_bus_db() if bus_name == HllAudio.BUS_MUSIC else volume_to_db(volume)
	AudioServer.set_bus_volume_db(index, db)
