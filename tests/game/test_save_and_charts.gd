extends GdUnitTestSuite
## Save and load of the solo campaign, and the hit log the session validates.

const PATH := "user://test_save.json"


func after_test() -> void:
	HllSave.delete(PATH)


func test_save_round_trip_keeps_state_and_memory() -> void:
	var campaign := CampaignState.new()
	campaign.rng_seed = 99
	campaign.day_index = 3
	campaign.set_q(&"suspicion", 42.0)
	campaign.set_q(&"vase_broken", true)
	campaign.set_q(&"night_enemy", &"haunted_mobile")
	campaign.log_event(&"storylet", &"day_vase_wobble")
	var memory := HllMemory.new()
	memory.learn(&"binky_blast", campaign, 0.7)
	var habits := HllMemory.new(HllLoopRules.habit_config())
	habits.learn(&"dog", campaign, 0.6)
	assert_int(HllSave.save_game(campaign, memory, habits, PATH)).is_equal(OK)
	var loaded := HllSave.load_game(PATH)
	var back: CampaignState = loaded["campaign"]
	assert_int(back.day_index).is_equal(3)
	assert_int(back.rng_seed).is_equal(99)
	assert_float(float(back.get_q(&"suspicion"))).is_equal(42.0)
	assert_bool(back.has_flag(&"vase_broken")).is_true()
	assert_str(str(back.get_q(&"night_enemy"))).is_equal("haunted_mobile")
	assert_int(back.journal.size()).is_equal(1)
	assert_float(loaded["memory"].strength_of(&"binky_blast")).is_equal_approx(0.7, 0.001)
	assert_float(loaded["habits"].strength_of(&"dog")).is_equal_approx(0.6, 0.001)


func test_missing_or_broken_save_loads_nothing() -> void:
	assert_bool(HllSave.load_game(PATH).is_empty()).is_true()
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	assert_bool(HllSave.load_game(PATH).is_empty()).is_true()


func test_chart_run_hit_log_passes_session_validation() -> void:
	var chart := [{"beat": 0.0, "lane": 0}, {"beat": 0.0, "lane": 1}, {"beat": 1.0, "lane": 2}]
	var run := HllChartRun.new(chart, 0.5, 4.0)
	run.press(0, run.times[0])
	run.update(run.times[2] + 1.0)
	var hits := run.hit_log()
	var accuracy := float(run.result()["accuracy"])
	assert_str(HllSession.validate_score(3, accuracy, hits)).is_equal("")


func test_short_move_charts_are_topped_up_from_the_track() -> void:
	var short_move := HllBattleData.move(&"nap_shield")
	assert_int(short_move.chart.size()).is_less(HllBattleData.MIN_NOTES)
	var chart := HllBattleData.chart_for(short_move, 5)
	assert_int(chart.size()).is_greater_equal(HllBattleData.MIN_NOTES)
	assert_array(chart).is_equal(HllBattleData.chart_for(short_move, 5))
	var long_move := HllBattleData.move(&"teething_chomp")
	assert_int(HllBattleData.chart_for(long_move, 5).size()).is_equal(long_move.chart.size())


func test_theme_has_chunky_outlined_labels() -> void:
	var theme := HllThemeBuilder.build()
	assert_int(theme.get_constant("outline_size", "Label")).is_greater(0)
	assert_that(theme.get_color("font_outline_color", "Label")).is_equal(Palette.INK)
