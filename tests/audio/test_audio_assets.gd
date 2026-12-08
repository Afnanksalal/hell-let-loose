extends GdUnitTestSuite
## Every sound effect and music track the code names exists and has the
## expected length.


func test_every_sfx_file_exists() -> void:
	for id in HllAudio.SFX_IDS:
		var path := HllAudio.SFX_DIR + String(id) + ".wav"
		assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_every_music_file_exists() -> void:
	for id in HllAudio.MUSIC_IDS:
		var path := HllAudio.MUSIC_DIR + String(id) + ".wav"
		assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_sfx_list_has_22_entries() -> void:
	assert_int(HllAudio.SFX_IDS.size()).is_equal(22)


func test_battle_track_is_32_bars_at_120_bpm() -> void:
	var wav := load("res://assets/audio/music/battle_01.wav") as AudioStreamWAV
	assert_int(wav.mix_rate).is_equal(44100)
	assert_float(wav.get_length()).is_equal_approx(64.0, 0.001)


func test_music_tracks_are_about_a_minute() -> void:
	for id in HllAudio.MUSIC_IDS:
		var wav := load(HllAudio.MUSIC_DIR + String(id) + ".wav") as AudioStreamWAV
		assert_float(wav.get_length()).is_between(55.0, 70.0)
