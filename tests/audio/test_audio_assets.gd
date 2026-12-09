extends GdUnitTestSuite
## Every sound effect and music track the code names exists and has the
## expected length.


func test_every_sfx_file_exists() -> void:
	for id in HllAudio.SFX_IDS:
		for path in HllAudio.sfx_paths(id):
			assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_sfx_files_decode_as_ogg() -> void:
	for id in HllAudio.SFX_IDS:
		for path in HllAudio.sfx_paths(id):
			var stream := load(path) as AudioStreamOggVorbis
			assert_object(stream).override_failure_message(path).is_not_null()
			assert_float(stream.get_length()).override_failure_message(path).is_between(0.03, 4.0)


func test_frequent_sounds_have_round_robin_sets() -> void:
	for id: StringName in [
		&"footstep_soft", &"hit_light", &"hit_heavy", &"note_hit_perfect", &"toot"
	]:
		(
			assert_int(HllAudio.sfx_paths(id).size())
			. override_failure_message(String(id))
			. is_greater_equal(3)
		)


func test_new_system_sounds_are_listed() -> void:
	for id: StringName in [&"diaper_splat", &"toot", &"unlock", &"craft_hammer", &"boss_surge"]:
		assert_bool(HllAudio.SFX_IDS.has(id)).override_failure_message(String(id)).is_true()
	for kind in ["rhythm", "chord", "crawl", "dodge", "mash", "needle", "simon", "throw"]:
		assert_bool(HllAudio.SFX_IDS.has(StringName("fight_%s_hit" % kind))).is_true()
		assert_bool(HllAudio.SFX_IDS.has(StringName("fight_%s_start" % kind))).is_true()


func test_every_music_file_exists() -> void:
	for id in HllAudio.MUSIC_IDS:
		var path := HllAudio.MUSIC_DIR + String(id) + ".wav"
		assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_sfx_list_has_49_entries() -> void:
	assert_int(HllAudio.SFX_IDS.size()).is_equal(49)


func test_battle_track_is_32_bars_at_120_bpm() -> void:
	var wav := load("res://assets/audio/music/battle_01.wav") as AudioStreamWAV
	assert_int(wav.mix_rate).is_equal(44100)
	assert_float(wav.get_length()).is_equal_approx(64.0, 0.001)


func test_music_tracks_are_about_a_minute() -> void:
	for id in HllAudio.MUSIC_IDS:
		var wav := load(HllAudio.MUSIC_DIR + String(id) + ".wav") as AudioStreamWAV
		assert_float(wav.get_length()).is_between(55.0, 70.0)
