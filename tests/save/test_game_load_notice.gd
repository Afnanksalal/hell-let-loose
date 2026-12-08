extends GdUnitTestSuite
## What the game does when "continue" meets a save it cannot load as written.

const MAIN := preload("res://game/scenes/main.tscn")


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	add_child(game)
	return game


func before_test() -> void:
	HllSave.delete()


func after_test() -> void:
	HllSave.delete()


func _save_day(day: int) -> void:
	var state := CampaignState.new()
	state.day_index = day
	(
		assert_int(
			HllSave.save_game(state, HllMemory.new(), HllMemory.new(HllLoopRules.habit_config()))
		)
		. is_equal(OK)
	)


func test_continuing_with_no_save_starts_a_new_game_without_a_notice() -> void:
	var game := _game()
	game.start_solo(true, 7)
	assert_str(game.load_notice).is_empty()
	assert_int(game.campaign.day_index).is_equal(0)


func test_continuing_a_good_save_resumes_it_without_a_notice() -> void:
	_save_day(4)
	var game := _game()
	game.start_solo(true)
	assert_str(game.load_notice).is_empty()
	assert_int(game.campaign.day_index).is_equal(4)


func test_a_damaged_save_with_a_backup_resumes_from_the_backup_and_says_so() -> void:
	_save_day(3)
	_save_day(4)
	HllSaveSamples.write_bytes(HllSave.PATH, "{ broken".to_utf8_buffer())
	var game := _game()
	game.start_solo(true)
	assert_str(game.load_notice).contains("backup")
	assert_int(game.campaign.day_index).is_equal(3)


func test_a_damaged_save_with_no_backup_starts_new_and_says_so() -> void:
	HllSaveSamples.write_bytes(HllSave.PATH, "{ broken".to_utf8_buffer())
	var game := _game()
	game.start_solo(true, 9)
	assert_str(game.load_notice).is_not_empty()
	assert_int(game.campaign.day_index).is_equal(0)
	assert_int(game.campaign.rng_seed).is_equal(9)


func test_a_save_from_a_newer_version_is_reported_and_never_overwritten() -> void:
	var body := JSON.stringify(HllSaveCodec.plain_data(HllSaveSamples.payload()), "", true)
	var newer := HllSaveSamples.envelope("campaign", body, HllSaveCodec.CURRENT_VERSION + 1)
	HllSaveSamples.write_bytes(HllSave.PATH, newer)
	var game := _game()
	game.start_solo(true, 9)
	assert_str(game.load_notice).contains("newer")
	assert_int(game.campaign.day_index).is_equal(0)
	HllGameSaves.solo(game)
	assert_array(HllSaveSamples.read_bytes(HllSave.PATH)).is_equal(newer)
	assert_bool(FileAccess.file_exists(HllSave.PATH + HllSaveStore.BACKUP_SUFFIX)).is_false()
