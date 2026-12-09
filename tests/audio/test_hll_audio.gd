extends GdUnitTestSuite
## Seconds and beats math, bus creation and the voice pool.


func test_seconds_to_beats_at_120_bpm() -> void:
	assert_float(HllAudio.seconds_to_beats(1.0, 120.0)).is_equal_approx(2.0, 0.0001)
	assert_float(HllAudio.seconds_to_beats(0.25, 120.0)).is_equal_approx(0.5, 0.0001)


func test_beats_to_seconds_round_trips() -> void:
	var beats := HllAudio.seconds_to_beats(3.7, 128.0)
	assert_float(HllAudio.beats_to_seconds(beats, 128.0)).is_equal_approx(3.7, 0.0001)


func test_beat_phase_and_bar() -> void:
	assert_float(HllAudio.beat_phase(5.25)).is_equal_approx(0.25, 0.0001)
	assert_int(HllAudio.bar_of(7.9)).is_equal(1)
	assert_int(HllAudio.bar_of(8.0)).is_equal(2)
	assert_int(HllAudio.bar_of(9.0, 3)).is_equal(3)


func test_ensure_buses_creates_music_and_sfx_once() -> void:
	HllAudio.ensure_buses()
	HllAudio.ensure_buses()
	assert_int(AudioServer.get_bus_index(HllAudio.BUS_MUSIC)).is_not_equal(-1)
	assert_int(AudioServer.get_bus_index(HllAudio.BUS_SFX)).is_not_equal(-1)
	var music_buses := 0
	for i in AudioServer.bus_count:
		if AudioServer.get_bus_name(i) == String(HllAudio.BUS_MUSIC):
			music_buses += 1
	assert_int(music_buses).is_equal(1)


func test_play_sfx_uses_pool_and_rejects_unknown_ids() -> void:
	var audio: HllAudio = auto_free(HllAudio.new())
	add_child(audio)
	assert_bool(audio.play_sfx(&"ui_click")).is_true()
	assert_bool(audio.play_sfx(&"not_a_sound")).is_false()
	for i in HllAudio.VOICE_COUNT + 4:
		assert_bool(audio.play_sfx(&"hit_light", 0.1)).is_true()


func test_play_music_sets_current_and_bpm() -> void:
	var audio: HllAudio = auto_free(HllAudio.new())
	add_child(audio)
	assert_bool(audio.play_music(&"battle_01", 0.0)).is_true()
	assert_str(String(audio.current_music)).is_equal("battle_01")
	assert_float(audio.get_music_bpm()).is_equal(HllMusicLibrary.bpm(&"battle_01"))
	assert_bool(audio.play_music(&"missing_track")).is_false()
	audio.stop_music(0.0)
	assert_str(String(audio.current_music)).is_equal("")
