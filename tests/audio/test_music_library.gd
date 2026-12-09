extends GdUnitTestSuite
## tracks.json is valid, every file exists and decodes, every beatmap fits its track, and every
## screen, stage, boss and minion resolves to a track (D270..D279).

const BOSS_DIR := "res://game/data/bosses/"
const LENGTH_TOLERANCE_SEC := 0.15


func test_the_library_has_no_problems() -> void:
	assert_array(HllMusicLibrary.check()).is_empty()


func test_every_track_decodes_and_matches_its_loop_points() -> void:
	for id in HllMusicLibrary.ids():
		var stream := load(HllMusicLibrary.file_path(id)) as AudioStreamOggVorbis
		assert_object(stream).override_failure_message("%s is not an ogg" % id).is_not_null()
		var length := stream.get_length()
		assert_float(length).override_failure_message("%s length" % id).is_between(40.0, 120.0)
		assert_float(HllMusicLibrary.loop_start(id)).is_equal(0.0)
		(
			assert_float(HllMusicLibrary.loop_end(id))
			. override_failure_message(
				"%s loop_end %s vs length %s" % [id, HllMusicLibrary.loop_end(id), length]
			)
			. is_equal_approx(length, LENGTH_TOLERANCE_SEC)
		)


func test_a_track_is_a_whole_number_of_bars_at_its_bpm() -> void:
	for id in HllMusicLibrary.ids():
		var e := HllMusicLibrary.entry(id)
		var beats := float(e["length_beats"])
		assert_float(fmod(beats, 4.0)).override_failure_message("%s beats" % id).is_equal(0.0)
		var seconds := beats * 60.0 / HllMusicLibrary.bpm(id)
		assert_float(seconds).override_failure_message("%s length vs bpm" % id).is_equal_approx(
			HllMusicLibrary.loop_end(id), LENGTH_TOLERANCE_SEC
		)


func test_every_fight_track_has_a_valid_beatmap_in_time_with_it() -> void:
	var fights := 0
	for id in HllMusicLibrary.ids():
		if not HllMusicLibrary.is_battle(id):
			continue
		fights += 1
		var map := HllBeatmap.load_from(HllMusicLibrary.beatmap_path(id))
		assert_object(map).override_failure_message("%s beatmap" % id).is_not_null()
		assert_array(Array(map.validate())).override_failure_message("%s beatmap" % id).is_empty()
		assert_float(map.bpm).is_equal_approx(HllMusicLibrary.bpm(id), 0.01)
		assert_float(map.length_beats).is_equal(float(HllMusicLibrary.entry(id)["length_beats"]))
		assert_float(map.beat_to_sec(map.length_beats)).is_equal_approx(
			HllMusicLibrary.loop_end(id), LENGTH_TOLERANCE_SEC
		)
		assert_int(map.get_chart(&"normal").size()).is_greater(map.get_chart(&"easy").size())
		assert_int(map.get_chart(&"hard").size()).is_greater_equal(map.get_chart(&"normal").size())
	assert_int(fights).is_greater_equal(11)


func test_every_cue_and_stage_resolves_to_a_track() -> void:
	for cue in HllMusicLibrary.all_cues():
		for stage in 5:
			var id := HllMusicLibrary.track_for_cue(cue, stage)
			assert_bool(HllMusicLibrary.has(id)).override_failure_message("cue %s" % cue).is_true()
	var days := {}
	for stage in 5:
		days[HllMusicLibrary.track_for_cue(&"day", stage)] = true
	assert_int(days.size()).is_equal(5)


func test_every_boss_has_its_own_fight_track() -> void:
	var seen := {}
	var dir := DirAccess.open(BOSS_DIR)
	assert_object(dir).is_not_null()
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var boss := StringName(file.get_basename())
		var track := HllMusicLibrary.fight_track(boss)
		(
			assert_bool(HllMusicLibrary.is_battle(track))
			. override_failure_message("boss %s" % boss)
			. is_true()
		)
		assert_str(String(track)).is_equal("boss_" + String(boss))
		seen[track] = true
	assert_int(seen.size()).is_equal(8)


func test_minions_get_a_stable_minion_track() -> void:
	for enemy in [&"sock_monster", &"haunted_mobile", &"dust_gremlin", &"x1", &"x2", &"x3", &"x4"]:
		var a := HllMusicLibrary.fight_track(enemy)
		assert_bool(HllMusicLibrary.MINION_TRACKS.has(a)).is_true()
		assert_str(String(HllMusicLibrary.fight_track(enemy))).is_equal(String(a))
	var kinds := {}
	for n in 40:
		kinds[HllMusicLibrary.fight_track(StringName("minion_%d" % n))] = true
	assert_int(kinds.size()).is_equal(3)


func test_provenance_is_recorded() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(HllMusicLibrary.PATH))
	assert_str(String((data as Dictionary)["provenance"])).contains("Google Lyria")
	for id in HllMusicLibrary.ids():
		var e := HllMusicLibrary.entry(id)
		assert_str(String(e["prompt"])).is_not_empty()
		(
			assert_bool((e["sources"] as Array).size() >= 2)
			. override_failure_message("%s sources" % id)
			. is_true()
		)
