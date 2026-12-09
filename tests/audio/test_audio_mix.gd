extends GdUnitTestSuite
## The mix end to end: the pause-menu sliders reach their own buses, volume 0 mutes a bus,
## a duck sits on top of the chosen music volume without overwriting it, a muted voice does
## not duck the music, and the settings survive a save and a load.

const TEST_SETTINGS := "user://test_audio_mix_settings.cfg"

var _saved: Dictionary = {}


func before_test() -> void:
	_saved = {
		"music": HllSettings.music_volume,
		"sfx": HllSettings.sfx_volume,
		"voice": HllSettings.voice_volume,
	}
	HllAudio.music_duck_db = 0.0


func after_test() -> void:
	HllSettings.music_volume = _saved["music"]
	HllSettings.sfx_volume = _saved["sfx"]
	HllSettings.voice_volume = _saved["voice"]
	HllSettings.apply()
	HllAudio.music_duck_db = 0.0
	var voice := HllVoice.get_voice()
	if voice != null:
		voice.stop()
		voice.active = DisplayServer.get_name() != "headless"
	DirAccess.remove_absolute(TEST_SETTINGS)


func _db(bus_name: StringName) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	assert_int(index).override_failure_message(String(bus_name)).is_not_equal(-1)
	return AudioServer.get_bus_volume_db(index)


func _menu() -> HllPauseMenu:
	var menu: HllPauseMenu = auto_free(HllPauseMenu.new())
	add_child(menu)
	return menu


func test_each_slider_moves_only_its_own_bus() -> void:
	HllSettings.music_volume = 1.0
	HllSettings.sfx_volume = 1.0
	HllSettings.voice_volume = 1.0
	HllSettings.apply()
	var menu := _menu()
	menu.voice_slider.value = 0.5
	assert_float(_db(HllVoice.BUS_VOICE)).is_equal_approx(linear_to_db(0.5), 0.01)
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(0.0, 0.01)
	assert_float(_db(HllAudio.BUS_SFX)).is_equal_approx(0.0, 0.01)
	menu.sfx_slider.value = 0.25
	assert_float(_db(HllAudio.BUS_SFX)).is_equal_approx(linear_to_db(0.25), 0.01)
	assert_float(_db(HllVoice.BUS_VOICE)).is_equal_approx(linear_to_db(0.5), 0.01)
	menu.music_slider.value = 0.75
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(linear_to_db(0.75), 0.01)
	assert_float(_db(HllAudio.BUS_SFX)).is_equal_approx(linear_to_db(0.25), 0.01)


func test_zero_mutes_each_bus_and_raising_it_unmutes() -> void:
	var menu := _menu()
	for pair: Array in [
		[menu.music_slider, HllAudio.BUS_MUSIC],
		[menu.sfx_slider, HllAudio.BUS_SFX],
		[menu.voice_slider, HllVoice.BUS_VOICE],
	]:
		var slider: HSlider = pair[0]
		var bus: StringName = pair[1]
		slider.value = 0.0
		assert_float(_db(bus)).override_failure_message("%s muted" % bus).is_equal(
			HllSettings.SILENT_DB
		)
		slider.value = 0.6
		assert_float(_db(bus)).override_failure_message("%s back" % bus).is_equal_approx(
			linear_to_db(0.6), 0.01
		)


func test_a_duck_sits_on_the_chosen_music_volume() -> void:
	HllSettings.music_volume = 0.5
	HllSettings.apply()
	var audio := get_tree().root.get_node("Audio") as HllAudio
	audio.duck_music(-10.0, 0.05)
	await audio._duck_tween.finished
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(linear_to_db(0.5) - 10.0, 0.05)
	# Moving the slider while ducked keeps the duck.
	HllSettings.music_volume = 1.0
	HllSettings.apply()
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(-10.0, 0.05)
	audio.unduck_music(0.05)
	await audio._duck_tween.finished
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(0.0, 0.05)


func test_muted_music_stays_silent_while_ducking() -> void:
	HllSettings.music_volume = 0.0
	HllSettings.apply()
	var audio := get_tree().root.get_node("Audio") as HllAudio
	audio.duck_music(-10.0, 0.05)
	await audio._duck_tween.finished
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal(HllSettings.SILENT_DB)
	audio.unduck_music(0.05)
	await audio._duck_tween.finished
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal(HllSettings.SILENT_DB)


func test_speaking_ducks_the_music_by_the_voice_duck_and_stopping_restores_it() -> void:
	HllSettings.music_volume = 0.5
	HllSettings.voice_volume = 1.0
	HllSettings.apply()
	var voice := HllVoice.get_voice()
	voice.active = true
	assert_bool(voice.speak_line("storylet.ep1_dawn_caught.text")).is_true()
	await get_tree().create_timer(0.5).timeout
	assert_float(HllAudio.music_duck_db).is_equal_approx(HllVoice.DUCK_DB, 0.1)
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(
		linear_to_db(0.5) + HllVoice.DUCK_DB, 0.1
	)
	voice.stop()
	await get_tree().create_timer(0.8).timeout
	assert_float(HllAudio.music_duck_db).is_equal_approx(0.0, 0.1)
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(linear_to_db(0.5), 0.1)


func test_a_muted_voice_does_not_duck_the_music() -> void:
	HllSettings.music_volume = 0.5
	HllSettings.voice_volume = 0.0
	HllSettings.apply()
	var voice := HllVoice.get_voice()
	voice.active = true
	assert_bool(voice.speak_line("storylet.ep1_dawn_caught.text")).is_true()
	await get_tree().create_timer(0.5).timeout
	assert_float(HllAudio.music_duck_db).is_equal_approx(0.0, 0.01)
	assert_float(_db(HllAudio.BUS_MUSIC)).is_equal_approx(linear_to_db(0.5), 0.05)
	assert_float(_db(HllVoice.BUS_VOICE)).is_equal(HllSettings.SILENT_DB)
	voice.stop()


func test_volumes_survive_a_save_and_a_load() -> void:
	HllSettings.music_volume = 0.3
	HllSettings.sfx_volume = 0.0
	HllSettings.voice_volume = 0.65
	assert_int(HllSettings.save_settings(TEST_SETTINGS)).is_equal(OK)
	HllSettings.music_volume = 1.0
	HllSettings.sfx_volume = 1.0
	HllSettings.voice_volume = 1.0
	HllSettings.load_settings(TEST_SETTINGS)
	assert_float(HllSettings.music_volume).is_equal_approx(0.3, 0.001)
	assert_float(HllSettings.sfx_volume).is_equal(0.0)
	assert_float(HllSettings.voice_volume).is_equal_approx(0.65, 0.001)
	assert_float(_db(HllAudio.BUS_SFX)).is_equal(HllSettings.SILENT_DB)
	assert_float(_db(HllVoice.BUS_VOICE)).is_equal_approx(linear_to_db(0.65), 0.01)


func test_text_without_a_recording_gets_a_speaker_bark_and_keeps_its_subtitle() -> void:
	var voice := HllVoice.get_voice()
	voice.active = true
	var line := "Nobody ever recorded this exact bubble text"
	assert_int(HllVoice.clips_for_text(line, &"narrator").size()).is_equal(0)
	assert_int(voice.speak_text(line, &"narrator", "dry", &"", false)).is_equal(1)
	assert_str(String(voice.current.get("speaker", ""))).is_equal("narrator")
	voice.stop()
	assert_int(voice.speak_text(line, &"babies", "dry", &"", false)).is_equal(1)
	assert_bool(HllVoice.BABY_VOICES.has(StringName(voice.current.get("speaker", &"")))).is_true()
	voice.stop()
