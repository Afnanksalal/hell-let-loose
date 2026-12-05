# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The story journal: objectives, shared and personal clues, what each character may
## see, and the saved form.

const ANA := &"ana"
const BEN := &"ben"
const OBJECTIVE := &"ep1_find_source"
const SHARED_CLUE := &"ep1_clue_crumbs"
const PERSONAL_CLUE := &"ep1_clue_dog_nose"
const LATE_CLUE := &"ep1_clue_basket"

var _registry: HllRegistry


func before_test() -> void:
	_registry = HllContent.load_all()


func _ids(view: Array[Dictionary]) -> Array:
	var out: Array = []
	for objective in view:
		for clue: Dictionary in objective["clues"]:
			out.append(clue["id"])
	return out


# --- objectives --------------------------------------------------------------------


func test_an_objective_opens_once_and_closes_once() -> void:
	var journal := HllStoryJournal.new()
	assert_bool(journal.open_objective(OBJECTIVE, 1)).is_true()
	assert_bool(journal.open_objective(OBJECTIVE, 2)).is_false()
	assert_str(journal.objective_state(OBJECTIVE)).is_equal("active")
	assert_bool(journal.complete_objective(OBJECTIVE)).is_true()
	assert_bool(journal.fail_objective(OBJECTIVE)).is_false()
	assert_str(journal.objective_state(OBJECTIVE)).is_equal("done")
	assert_bool(journal.open_objective(OBJECTIVE, 3)).is_false()


func test_closing_an_objective_that_never_opened_changes_nothing() -> void:
	var journal := HllStoryJournal.new()
	assert_bool(journal.complete_objective(OBJECTIVE)).is_false()
	assert_bool(journal.fail_objective(OBJECTIVE)).is_false()
	assert_str(journal.objective_state(OBJECTIVE)).is_empty()
	assert_dict(journal.objectives).is_empty()


func test_interrupting_and_resuming_moves_only_active_objectives() -> void:
	var journal := HllStoryJournal.new()
	journal.open_objective(&"a", 0)
	journal.open_objective(&"b", 0)
	journal.complete_objective(&"b")
	assert_int(journal.interrupt_objectives()).is_equal(1)
	assert_str(journal.objective_state(&"a")).is_equal("interrupted")
	assert_str(journal.objective_state(&"b")).is_equal("done")
	assert_int(journal.interrupt_objectives()).is_equal(0)
	assert_int(journal.resume_objectives()).is_equal(1)
	assert_str(journal.objective_state(&"a")).is_equal("active")


func test_an_interrupted_objective_can_still_be_failed_or_completed() -> void:
	var journal := HllStoryJournal.new()
	journal.open_objective(&"a", 0)
	journal.interrupt_objectives()
	assert_bool(journal.fail_objective(&"a")).is_true()
	assert_str(journal.objective_state(&"a")).is_equal("failed")


func test_the_number_of_objectives_is_capped() -> void:
	var journal := HllStoryJournal.new()
	for i in HllStoryJournal.MAX_OBJECTIVES:
		assert_bool(journal.open_objective(StringName("o_%d" % i), 0)).is_true()
	assert_bool(journal.open_objective(&"one_too_many", 0)).is_false()


# --- clues -----------------------------------------------------------------------------


func test_a_shared_clue_is_found_once_for_the_party() -> void:
	var journal := HllStoryJournal.new()
	assert_bool(journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 1)).is_true()
	assert_bool(journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, BEN, 2)).is_false()
	assert_int(journal.clues.size()).is_equal(1)
	assert_bool(journal.has_clue(SHARED_CLUE, BEN)).is_true()
	assert_bool(journal.has_shared_clue(SHARED_CLUE)).is_true()


func test_a_personal_clue_belongs_to_the_one_who_found_it() -> void:
	var journal := HllStoryJournal.new()
	assert_bool(journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, ANA, 1)).is_true()
	assert_bool(journal.has_clue(PERSONAL_CLUE, ANA)).is_true()
	assert_bool(journal.has_clue(PERSONAL_CLUE, BEN)).is_false()
	assert_bool(journal.has_shared_clue(PERSONAL_CLUE)).is_false()
	assert_bool(journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, BEN, 2)).is_true()
	assert_int(journal.clues.size()).is_equal(2)


func test_clue_discoveries_are_capped() -> void:
	var journal := HllStoryJournal.new()
	for i in HllStoryJournal.MAX_CLUES:
		(
			assert_bool(journal.discover(StringName("c_%d" % i), HllClue.Scope.SHARED, ANA, 0))
			. is_true()
		)
	assert_bool(journal.discover(&"one_too_many", HllClue.Scope.SHARED, ANA, 0)).is_false()


func test_clues_found_counts_each_clue_of_the_objective_once() -> void:
	var journal := HllStoryJournal.new()
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 0)
	journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, ANA, 0)
	journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, BEN, 0)
	journal.discover(&"clue_not_in_registry", HllClue.Scope.SHARED, ANA, 0)
	assert_int(journal.clues_found(_registry, OBJECTIVE)).is_equal(2)
	assert_bool(journal.is_solvable(_registry, OBJECTIVE)).is_true()
	assert_bool(journal.is_solvable(_registry, &"no_such_objective")).is_false()


func test_one_clue_is_not_enough_for_an_objective_that_needs_two() -> void:
	var journal := HllStoryJournal.new()
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 0)
	assert_bool(journal.is_solvable(_registry, OBJECTIVE)).is_false()


# --- what a character sees ---------------------------------------------------------------


func test_the_view_is_empty_until_an_objective_opens() -> void:
	var journal := HllStoryJournal.new()
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 0)
	assert_array(journal.view(_registry, ANA)).is_empty()


func test_the_view_lists_only_discovered_clues_and_never_the_rest() -> void:
	var journal := HllStoryJournal.new()
	journal.open_objective(OBJECTIVE, 1)
	var view := journal.view(_registry, ANA)
	assert_int(view.size()).is_equal(1)
	assert_str(view[0]["state"]).is_equal("active")
	assert_int(view[0]["found"]).is_equal(0)
	assert_array(view[0]["clues"]).is_empty()
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 1)
	assert_array(_ids(journal.view(_registry, ANA))).contains_exactly([SHARED_CLUE])
	# Nothing in the view names, counts or hints at the clues still hidden.
	var text := JSON.stringify(HllSaveCodec.plain_data(journal.view(_registry, ANA)))
	assert_str(text).not_contains(String(LATE_CLUE))
	assert_str(text).not_contains(String(PERSONAL_CLUE))
	assert_str(text).not_contains("The nest")
	assert_str(text).not_contains("needed")


func test_shared_clues_show_for_everyone_and_personal_ones_only_for_the_finder() -> void:
	var journal := HllStoryJournal.new()
	journal.open_objective(OBJECTIVE, 1)
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 1)
	journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, ANA, 1)
	assert_array(_ids(journal.view(_registry, ANA))).contains_exactly_in_any_order(
		[SHARED_CLUE, PERSONAL_CLUE]
	)
	assert_array(_ids(journal.view(_registry, BEN))).contains_exactly([SHARED_CLUE])


func test_a_character_who_missed_the_moment_still_sees_the_shared_clue() -> void:
	var journal := HllStoryJournal.new()
	journal.open_objective(OBJECTIVE, 1)
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 1)
	var late_joiner := journal.view(_registry, &"cara")
	assert_array(_ids(late_joiner)).contains_exactly([SHARED_CLUE])
	assert_bool(late_joiner[0]["clues"][0]["shared"]).is_true()


func test_objectives_are_listed_in_the_order_they_opened() -> void:
	var journal := HllStoryJournal.new()
	journal.objectives = {
		"ep1_find_source": {"state": "active", "day": 3},
		"not_authored": {"state": "active", "day": 1},
	}
	var view := journal.view(_registry, ANA)
	assert_int(view.size()).is_equal(1)
	assert_str(String(view[0]["id"])).is_equal("ep1_find_source")


# --- narration told ---------------------------------------------------------------------


func test_a_line_is_marked_told_once() -> void:
	var journal := HllStoryJournal.new()
	assert_bool(journal.mark_narrated(&"l")).is_true()
	assert_bool(journal.mark_narrated(&"l")).is_false()
	assert_bool(journal.was_narrated(&"l")).is_true()
	assert_bool(journal.was_narrated(&"other")).is_false()


# --- saved form -------------------------------------------------------------------------


func _busy_journal() -> HllStoryJournal:
	var journal := HllStoryJournal.new()
	journal.open_objective(OBJECTIVE, 2)
	journal.discover(SHARED_CLUE, HllClue.Scope.SHARED, ANA, 2)
	journal.discover(PERSONAL_CLUE, HllClue.Scope.PERSONAL, BEN, 2)
	journal.mark_narrated(&"ep1_n_trail")
	journal.interrupt_objectives()
	journal.pending = {"storylet": "ep1_night_sock_monster", "phase": 2}
	return journal


func test_the_journal_survives_its_saved_form() -> void:
	var original := _busy_journal()
	var back := HllStoryJournal.from_dict(original.to_dict())
	assert_dict(back.to_dict()).is_equal(original.to_dict())
	assert_array(_ids(back.view(_registry, BEN))).contains_exactly_in_any_order(
		[SHARED_CLUE, PERSONAL_CLUE]
	)
	assert_array(_ids(back.view(_registry, ANA))).contains_exactly([SHARED_CLUE])
	assert_str(back.objective_state(OBJECTIVE)).is_equal("interrupted")


func test_the_saved_form_survives_json_where_numbers_come_back_as_floats() -> void:
	var original := _busy_journal()
	var plain: Variant = HllSaveCodec.plain_data(original.to_dict())
	var parsed: Variant = JSON.parse_string(JSON.stringify(plain))
	var back := HllStoryJournal.from_dict(parsed)
	assert_dict(back.to_dict()).is_equal(original.to_dict())


func test_restoring_bad_data_changes_nothing_and_says_why() -> void:
	var journal := _busy_journal()
	var before := journal.to_dict()
	var bad_cases: Array = [
		"not a dictionary",
		{},
		{
			"version": 1,
			"objectives": {"a": {"state": "weird", "day": 0}},
			"clues": [],
			"narrated": []
		},
		{
			"version": 1,
			"objectives": {},
			"clues": [{"id": "Bad Id", "day": 0, "by": "x", "scope": 0}],
			"narrated": []
		},
		{"version": 1, "objectives": {}, "clues": [], "narrated": [], "extra": 1},
		{
			"version": 1,
			"objectives": {},
			"clues": [{"id": "c", "day": -1, "by": "x", "scope": 0}],
			"narrated": []
		},
		{
			"version": 1,
			"objectives": {},
			"clues": [{"id": "c", "day": 0, "by": "x", "scope": 7}],
			"narrated": []
		},
		{
			"version": 1,
			"objectives": {},
			"clues": [],
			"narrated": [],
			"pending": {"storylet": "x", "phase": 9}
		},
	]
	for bad: Variant in bad_cases:
		assert_str(journal.restore(bad)).is_not_empty()
		assert_dict(journal.to_dict()).is_equal(before)


func test_from_dict_with_bad_data_gives_an_empty_journal() -> void:
	var journal := HllStoryJournal.from_dict({"nonsense": true})
	assert_dict(journal.objectives).is_empty()
	assert_array(journal.clues).is_empty()


func test_oversize_saved_lists_are_refused() -> void:
	var clues: Array = []
	for i in HllStoryJournal.MAX_CLUES + 1:
		clues.append({"id": "c_%d" % i, "day": 0, "by": "ana", "scope": 0})
	var data := {"version": 1, "objectives": {}, "clues": clues, "narrated": []}
	assert_str(HllStoryJournal.new().restore(data)).is_not_empty()
