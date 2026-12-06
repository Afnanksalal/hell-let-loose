extends GdUnitTestSuite
## The generation change under failure: a step that fails leaves the save as it was, and every
## archived generation can be restored.

const PATH := "user://test_generation_recovery.json"
const ENDING: StringName = &"the_blob"

var transition: HllGenerationTransition
var store: HllSaveStore


func before_test() -> void:
	store = HllSaveStore.new()
	transition = HllGenerationTransition.new(store)
	_cleanup()


func after_test() -> void:
	_cleanup()


func _cleanup() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 2))


func _save_finished() -> Dictionary:
	var payload := HllProgressionSamples.finished_payload()
	assert_bool(store.write(PATH, HllSaveCodec.KIND_CAMPAIGN, payload).ok()).is_true()
	return payload


func _saved() -> HllSaveCodec.Loaded:
	return store.read(PATH, HllSaveCodec.KIND_CAMPAIGN)


func test_a_failed_archive_write_leaves_the_save_untouched() -> void:
	var payload := _save_finished()
	var flaky := HllFlakyStore.new()
	flaky.fail_suffixes = [".gen1.archive"]
	var result := HllGenerationTransition.new(flaky).begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.ARCHIVE_FAILED)
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(1)
	assert_array(flaky.writes).is_empty()


func test_a_damaged_archive_stops_the_transition_before_the_commit() -> void:
	var payload := _save_finished()
	var flaky := HllFlakyStore.new()
	flaky.corrupt_after_write = [".gen1.archive"]
	var result := HllGenerationTransition.new(flaky).begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.VERIFY_FAILED)
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(1)
	assert_array(flaky.writes).contains_exactly([HllGenerationTransition.archive_path(PATH, 1)])


func test_a_failed_commit_keeps_the_old_save_and_the_verified_archive() -> void:
	var payload := _save_finished()
	var flaky := HllFlakyStore.new()
	flaky.fail_suffixes = ["test_generation_recovery.json"]
	var result := HllGenerationTransition.new(flaky).begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.COMMIT_FAILED)
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(1)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_true()
	var retry := transition.begin(PATH, payload, ENDING)
	assert_bool(retry.ok()).is_true()
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(2)


func test_a_commit_that_does_not_read_back_is_undone_from_the_archive() -> void:
	var payload := _save_finished()
	var flaky := HllFlakyStore.new()
	flaky.corrupt_after_write = ["test_generation_recovery.json"]
	var result := HllGenerationTransition.new(flaky).begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.COMMIT_FAILED)
	var back := _saved()
	assert_bool(back.ok()).is_true()
	assert_int(int(back.payload["legacy"]["generation"])).is_equal(1)


func test_restore_puts_the_finished_generation_back_exactly() -> void:
	var payload := _save_finished()
	var digest := transition.digest_of(payload)
	assert_bool(transition.begin(PATH, payload, ENDING).ok()).is_true()
	var restored := transition.restore(PATH, 1)
	assert_int(restored.status).is_equal(HllGenerationTransition.Status.RESTORED)
	assert_str(restored.digest).is_equal(digest)
	var back := _saved()
	assert_int(int(back.payload["legacy"]["generation"])).is_equal(1)
	assert_str(HllGenerationTransition.digest_of_loaded(back.payload)).is_equal(digest)
	assert_bool(transition.begin(PATH, back.payload, ENDING).ok()).is_true()


func test_restore_works_when_the_new_save_is_destroyed() -> void:
	var payload := _save_finished()
	transition.begin(PATH, payload, ENDING)
	HllSaveStore.delete(PATH)
	HllSaveSamples.write_bytes(PATH, "garbage".to_utf8_buffer())
	var restored := transition.restore(PATH, 1)
	assert_bool(restored.ok()).is_true()
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(1)


func test_restore_refuses_a_missing_or_altered_archive_and_changes_nothing() -> void:
	var payload := _save_finished()
	assert_int(transition.restore(PATH, 1).status).is_equal(
		HllGenerationTransition.Status.NO_ARCHIVE
	)
	transition.begin(PATH, payload, ENDING)
	var other := HllProgressionSamples.finished_payload()
	other["campaign"]["day_index"] = 77
	store.write(HllGenerationTransition.archive_path(PATH, 1), HllSaveCodec.KIND_CAMPAIGN, other)
	var before := FileAccess.get_file_as_bytes(PATH)
	var altered := transition.restore(PATH, 1)
	assert_int(altered.status).is_equal(HllGenerationTransition.Status.ARCHIVE_DAMAGED)
	assert_array(FileAccess.get_file_as_bytes(PATH)).is_equal(before)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))
	HllSaveSamples.write_bytes(
		HllGenerationTransition.archive_path(PATH, 1), "{ nope".to_utf8_buffer()
	)
	assert_int(transition.restore(PATH, 1).status).is_equal(
		HllGenerationTransition.Status.ARCHIVE_DAMAGED
	)
	assert_array(FileAccess.get_file_as_bytes(PATH)).is_equal(before)


func test_two_generations_keep_both_archives_and_restore_either() -> void:
	var payload := _save_finished()
	var first := transition.begin(PATH, payload, ENDING)
	var second_input: Dictionary = first.payload.duplicate(true)
	second_input["campaign"]["qualities"]["finale_complete"] = true
	second_input["legacy"]["stages"] = {"cy": {"stage": 4, "since_day": 1}}
	store.write(PATH, HllSaveCodec.KIND_CAMPAIGN, second_input)
	var second := transition.begin(PATH, second_input, &"hedge_war")
	assert_bool(second.ok()).is_true()
	assert_int(second.payload["legacy"]["archives"].size()).is_equal(2)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_true()
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 2))).is_true()
	assert_bool(transition.restore(PATH, 2).ok()).is_true()
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(2)
	assert_bool(transition.restore(PATH, 1).ok()).is_true()
	assert_int(int(_saved().payload["legacy"]["generation"])).is_equal(1)


func test_deleting_the_save_with_the_facade_never_removes_an_archive() -> void:
	var payload := _save_finished()
	transition.begin(PATH, payload, ENDING)
	HllSave.delete(PATH)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_true()


func test_heirlooms_are_capped_and_the_oldest_stay_in_the_archive() -> void:
	var data := HllInheritance.load_default()
	data.max_heirlooms = 1
	var capped := HllGenerationTransition.new(store, data)
	_save_finished()
	var next := capped.begin(PATH, HllProgressionSamples.finished_payload(), ENDING).payload
	assert_int((next["legacy"]["heirlooms"] as Array).size()).is_equal(1)
	assert_bool(capped.restore(PATH, 1).ok()).is_true()
