extends GdUnitTestSuite
## The story journal inside the versioned campaign save: a round trip, an upgrade from
## the version that had no journal, and refusal of a damaged journal.

const PATH := "user://test_story_save/save.json"
const OBJECTIVE := &"ep1_find_source"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	HllSave.delete(PATH)


func after_test() -> void:
	HllSave.delete(PATH)


func _journal() -> HllStoryJournal:
	var journal := HllStoryJournal.new()
	journal.open_objective(OBJECTIVE, 1)
	journal.discover(&"ep1_clue_crumbs", HllClue.Scope.SHARED, &"ana", 1)
	journal.discover(&"ep1_clue_dog_nose", HllClue.Scope.PERSONAL, &"ana", 1)
	journal.mark_narrated(&"ep1_n_trail")
	journal.pending = {"storylet": "ep1_sunset_laundry_chat", "phase": 1}
	return journal


func _save(journal: HllStoryJournal) -> void:
	var state := HllSaveSamples.campaign()
	var written := HllSave.save_game(
		state, HllSaveSamples.memory(state), HllSaveSamples.habits(state), PATH, null, null, journal
	)
	assert_int(written).is_equal(OK)


func test_the_journal_is_part_of_the_current_save_version() -> void:
	assert_int(HllSaveCodec.CURRENT_VERSION).is_equal(5)
	assert_bool(HllSaveSamples.payload().has("story")).is_true()


func test_a_journal_round_trips_through_the_save_file() -> void:
	var journal := _journal()
	_save(journal)
	var loaded := HllSave.load_game(PATH)
	var back: HllStoryJournal = loaded["story"]
	assert_dict(back.to_dict()).is_equal(journal.to_dict())
	assert_bool(back.has_clue(&"ep1_clue_dog_nose", &"ana")).is_true()
	assert_bool(back.has_clue(&"ep1_clue_dog_nose", &"ben")).is_false()
	assert_bool(back.was_narrated(&"ep1_n_trail")).is_true()
	assert_str(String(back.pending["storylet"])).is_equal("ep1_sunset_laundry_chat")


func test_saving_without_a_journal_saves_an_empty_one() -> void:
	var state := HllSaveSamples.campaign()
	HllSave.save_game(state, HllSaveSamples.memory(state), HllSaveSamples.habits(state), PATH)
	var back: HllStoryJournal = HllSave.load_game(PATH)["story"]
	assert_dict(back.objectives).is_empty()
	assert_array(back.clues).is_empty()


func test_the_saved_journal_is_identical_when_saved_twice() -> void:
	_save(_journal())
	var first := HllSaveSamples.read_bytes(PATH)
	HllSave.delete(PATH)
	_save(_journal())
	assert_array(HllSaveSamples.read_bytes(PATH)).is_equal(first)


# --- upgrading ------------------------------------------------------------------------------


func _version_two_bytes() -> PackedByteArray:
	var body := HllSaveSamples.payload()
	body.erase("story")
	var text := JSON.stringify(HllSaveCodec.plain_data(body))
	return HllSaveSamples.envelope("campaign", text, 2)


func test_a_version_two_save_upgrades_with_an_empty_journal_and_keeps_everything_else() -> void:
	HllSaveSamples.write_bytes(PATH, _version_two_bytes())
	var result := HllSave.load_result(PATH)
	assert_int(result.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(result.migrated).is_true()
	assert_int(result.version).is_equal(2)
	var loaded := HllSave.from_payload(result.payload)
	var state: CampaignState = loaded["campaign"]
	assert_int(state.day_index).is_equal(6)
	assert_int(state.journal.size()).is_equal(2)
	assert_bool(state.has_flag(&"vase_broken")).is_true()
	assert_dict((loaded["story"] as HllStoryJournal).objectives).is_empty()


func test_a_version_one_save_upgrades_through_both_steps() -> void:
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.legacy_v1_bytes())
	var result := HllSave.load_result(PATH)
	assert_int(result.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(result.payload.has("story")).is_true()
	assert_bool(result.payload.has("items")).is_true()


func test_an_upgraded_save_is_written_back_in_the_current_version() -> void:
	HllSaveSamples.write_bytes(PATH, _version_two_bytes())
	var loaded := HllSave.load_game(PATH)
	var state: CampaignState = loaded["campaign"]
	var journal: HllStoryJournal = loaded["story"]
	journal.open_objective(OBJECTIVE, 7)
	HllSave.save_game(state, loaded["memory"], loaded["habits"], PATH, null, null, journal)
	var again := HllSave.load_result(PATH)
	assert_bool(again.migrated).is_false()
	assert_int(again.version).is_equal(HllSaveCodec.CURRENT_VERSION)
	(
		assert_str(
			(HllSave.from_payload(again.payload)["story"] as HllStoryJournal).objective_state(
				OBJECTIVE
			)
		)
		. is_equal("active")
	)


func test_a_version_two_file_cannot_bring_a_journal_through_the_upgrade() -> void:
	# Version 2 had no journal, so the upgrade always starts from an empty one.
	var body := HllSaveSamples.payload()
	body["story"] = _journal().to_dict()
	var text := JSON.stringify(HllSaveCodec.plain_data(body))
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.envelope("campaign", text, 2))
	var result := HllSave.load_result(PATH)
	assert_int(result.status).is_equal(HllSaveCodec.Status.OK)
	(
		assert_dict((HllSave.from_payload(result.payload)["story"] as HllStoryJournal).objectives)
		. is_empty()
	)


# --- damage ---------------------------------------------------------------------------------


func _write_with_story(story: Variant) -> void:
	var body := HllSaveSamples.payload()
	body["story"] = story
	var text := JSON.stringify(HllSaveCodec.plain_data(body))
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.envelope("campaign", text))


func test_a_damaged_journal_makes_the_save_invalid() -> void:
	var damaged: Array = [
		"nope",
		{},
		{
			"version": 1,
			"objectives": {"o": {"state": "lost", "day": 0}},
			"clues": [],
			"narrated": []
		},
		{"version": 1, "objectives": {}, "clues": [{"id": "c"}], "narrated": []},
		{"version": 1, "objectives": {}, "clues": [], "narrated": [3]},
	]
	for story: Variant in damaged:
		_write_with_story(story)
		assert_int(HllSave.load_result(PATH).status).is_equal(HllSaveCodec.Status.INVALID)
		assert_dict(HllSave.load_game(PATH)).is_empty()


func test_a_save_without_the_story_field_is_invalid_in_the_current_version() -> void:
	var body := HllSaveSamples.payload()
	body.erase("story")
	var text := JSON.stringify(HllSaveCodec.plain_data(body))
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.envelope("campaign", text))
	assert_int(HllSave.load_result(PATH).status).is_equal(HllSaveCodec.Status.INVALID)
