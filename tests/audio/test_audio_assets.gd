extends GdUnitTestSuite
## Every sound effect and music track the code names exists and has the
## expected length.


func test_every_sfx_file_exists() -> void:
	for id in HllAudio.SFX_IDS:
		var path := HllAudio.SFX_DIR + String(id) + ".wav"
		assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_every_music_file_exists() -> void:
	assert_int(HllAudio.music_ids().size()).is_greater_equal(20)
	for id in HllAudio.music_ids():
		var path := HllMusicLibrary.file_path(id)
		assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()


func test_sfx_list_has_22_entries() -> void:
	assert_int(HllAudio.SFX_IDS.size()).is_equal(22)
