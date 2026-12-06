extends GdUnitTestSuite
## The generation handoff plays out inside the game: archive, verify, commit, then the old
## characters live on as the grown-ups of the next generation. A failure leaves the old save
## and no stage book.

const PATH := "user://test_stage_handoff.json"
const ENDING: StringName = &"the_blob"

var catalogue: HllStageCatalogue
var config: HllElderConfig
var store: HllSaveStore
var transition: HllGenerationTransition


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	config = HllStageSamples.elders()
	store = HllSaveStore.new()
	transition = HllGenerationTransition.new(store)
	_cleanup()


func after_test() -> void:
	_cleanup()


func _cleanup() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 2))


func _finished() -> Dictionary:
	var payload := HllStageSamples.finished_payload_with([&"bea"])
	assert_bool(store.write(PATH, HllSaveCodec.KIND_CAMPAIGN, payload).ok()).is_true()
	return payload


func _hand_over(payload: Dictionary, old_book: HllStageBook = null) -> HllStageHandoff.Result:
	return HllStageHandoff.hand_over(transition, catalogue, config, PATH, payload, ENDING, old_book)


func test_the_handoff_commits_and_returns_the_next_stage_book() -> void:
	var payload := _finished()
	var result := _hand_over(payload)
	assert_bool(result.ok()).is_true()
	assert_int(result.status).is_equal(HllStageHandoff.Status.STARTED)
	assert_int(result.transition.status).is_equal(HllGenerationTransition.Status.COMMITTED)
	var saved := store.read(PATH, HllSaveCodec.KIND_CAMPAIGN)
	assert_int(int(saved.payload["legacy"]["generation"])).is_equal(2)
	assert_bool(FileAccess.file_exists(result.transition.archive_path)).is_true()
	assert_int(result.book.elders.size()).is_equal(2)
	assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(result.section))).is_empty()
	(
		assert_dict(
			(
				HllStageBook
				. from_dict(
					HllSaveCodec.revive(HllSaveCodec.plain_data(result.section)) as Dictionary
				)
				. to_dict()
			)
		)
		. is_equal(result.section)
	)


func test_the_elders_are_the_old_characters_with_their_history() -> void:
	var payload := _finished()
	var legacy := HllLegacy.from_dict(payload["legacy"])
	var old := HllStageBook.new()
	var adult := HllStageSamples.legacy_at(&"ana", 4, 0)
	for i in 6:
		old.note_verb(catalogue, adult, &"ana", &"tell_story")
	old.note_verb(catalogue, adult, &"ana", &"fix_things")
	var result := _hand_over(payload, old)
	assert_bool(result.ok()).is_true()
	var ana := result.book.elder(&"ana")
	assert_array(ana.known_for).is_equal([&"tell_story", &"fix_things"])
	assert_int(ana.origin_generation).is_equal(legacy.generation)
	assert_str(String(ana.dominant_trait())).is_equal("wit")


func test_heirlooms_still_carry_with_their_generation() -> void:
	var result := _hand_over(_finished())
	var heirlooms: Array = result.transition.payload["legacy"]["heirlooms"]
	assert_int(heirlooms.size()).is_greater(0)
	for heirloom: Dictionary in heirlooms:
		assert_int(heirloom["generation"]).is_equal(1)
	assert_dict(result.transition.payload["memory"]["entries"]).is_empty()
	_assert_fresh_items(result.transition.payload)


func test_an_unfinished_game_does_not_start_and_returns_no_book() -> void:
	var payload := _finished()
	payload["campaign"]["qualities"].erase(&"finale_complete")
	payload["campaign"]["qualities"].erase("finale_complete")
	var result := _hand_over(payload)
	assert_bool(result.ok()).is_false()
	assert_int(result.status).is_equal(HllStageHandoff.Status.TRANSITION_FAILED)
	assert_int(result.transition.status).is_equal(HllGenerationTransition.Status.NOT_READY)
	assert_object(result.book).is_null()
	assert_dict(result.section).is_empty()
	(
		assert_int(
			int(store.read(PATH, HllSaveCodec.KIND_CAMPAIGN).payload["legacy"]["generation"])
		)
		. is_equal(1)
	)


func test_an_unknown_ending_does_not_start() -> void:
	var payload := _finished()
	var result := HllStageHandoff.hand_over(
		transition, catalogue, config, PATH, payload, &"surprise", null
	)
	assert_int(result.status).is_equal(HllStageHandoff.Status.TRANSITION_FAILED)
	assert_int(result.transition.status).is_equal(HllGenerationTransition.Status.UNKNOWN_ENDING)
	assert_object(result.book).is_null()


func test_a_failed_archive_leaves_the_save_and_gives_no_book() -> void:
	var payload := _finished()
	var flaky := HllFlakyStore.new()
	flaky.fail_suffixes = [".gen1.archive"]
	var result := HllStageHandoff.hand_over(
		HllGenerationTransition.new(flaky), catalogue, config, PATH, payload, ENDING, null
	)
	assert_int(result.status).is_equal(HllStageHandoff.Status.TRANSITION_FAILED)
	assert_int(result.transition.status).is_equal(HllGenerationTransition.Status.ARCHIVE_FAILED)
	assert_object(result.book).is_null()
	(
		assert_int(
			int(store.read(PATH, HllSaveCodec.KIND_CAMPAIGN).payload["legacy"]["generation"])
		)
		. is_equal(1)
	)


func test_a_failed_commit_keeps_the_archive_and_a_retry_works() -> void:
	var payload := _finished()
	var flaky := HllFlakyStore.new()
	flaky.fail_suffixes = ["test_stage_handoff.json"]
	var failed := HllStageHandoff.hand_over(
		HllGenerationTransition.new(flaky), catalogue, config, PATH, payload, ENDING, null
	)
	assert_int(failed.transition.status).is_equal(HllGenerationTransition.Status.COMMIT_FAILED)
	assert_object(failed.book).is_null()
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_true()
	var retry := _hand_over(payload)
	assert_bool(retry.ok()).is_true()


func test_bad_stage_data_stops_before_the_transition() -> void:
	var payload := _finished()
	var broken := HllStageCatalogue.new()
	broken.problems.append("broken")
	var result := HllStageHandoff.hand_over(transition, broken, config, PATH, payload, ENDING, null)
	assert_int(result.status).is_equal(HllStageHandoff.Status.BAD_DATA)
	assert_object(result.transition).is_null()
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_false()
	var bad_config := HllElderConfig.new()
	bad_config.problems.append("broken")
	var other := HllStageHandoff.hand_over(
		transition, catalogue, bad_config, PATH, payload, ENDING, null
	)
	assert_int(other.status).is_equal(HllStageHandoff.Status.BAD_DATA)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_false()


func test_the_restore_of_the_old_generation_still_works_after_a_handoff() -> void:
	var payload := _finished()
	assert_bool(_hand_over(payload).ok()).is_true()
	var restored := transition.restore(PATH, 1)
	assert_bool(restored.ok()).is_true()
	assert_int(int(restored.payload["legacy"]["generation"])).is_equal(1)


func test_the_next_generation_is_played_with_the_old_one_fading_and_a_mixed_party() -> void:
	var result := _hand_over(_finished())
	var book := result.book
	var state := CampaignState.from_dict(result.transition.payload["campaign"])
	var rules := HllAgeRules.load_default()
	var active_at_start := book.active_elders(config).size()
	assert_int(active_at_start).is_greater(0)
	var told: Array[String] = []
	var presence_by_season: Array[float] = []
	var parent: HllElder = null
	for elder in book.elder_list():
		if elder.role == HllElderConfig.ROLE_PARENT:
			parent = elder
	for day in range(1, config.season_days * 14):
		state.day_index = day
		book.end_day(state, config)
		if day % config.season_days == 0:
			presence_by_season.append(parent.presence(config))
			told.append_array(HllElderVoice.lines_for_day(parent, book, config, catalogue, 3, day))
	for i in range(1, presence_by_season.size()):
		assert_float(presence_by_season[i]).is_less_equal(presence_by_season[i - 1])
	assert_float(presence_by_season.back()).is_equal(0.0)
	assert_int(book.active_elders(config).size()).is_equal(0)
	assert_array(parent.remembered).is_not_empty()
	var party := HllStageParty.resolve(catalogue, rules, {&"new_baby": 0, &"older_sib": 2})
	assert_bool(party.ok()).is_true()
	assert_array(party.fight_styles()).is_equal(catalogue.at(0).fight_style_ids())
	assert_array(told).is_not_empty()


## The items are those of a new household for the same babies, and no old item carries (D260).
func _assert_fresh_items(payload: Dictionary) -> void:
	var babies: Array[StringName] = []
	for name: String in payload["household"]["babies"]:
		babies.append(StringName(name))
	var fresh: HllItemLedger = HllHouseItems.build(babies)["ledger"]
	assert_dict(payload["items"]).is_equal(HllSaveCodec.plain_data(fresh.to_dict()))
