extends GdUnitTestSuite
## The first episode, "the missing sock", played headlessly through every branch: every
## day choice, sunset choice, bedtime result, night choice, battle result and dawn choice,
## with the party's dog present and away and with calm and suspicious parents.

const OBJECTIVE := &"ep1_find_source"

var _registry: HllRegistry
var _runs: Array[HllEpisodeDriver] = []


func before() -> void:
	_registry = HllContent.load_all()
	_runs = _enumerate()


## Depth-first over the decision script: each unfinished script is extended by every
## option of the decision it stopped at.
func _enumerate() -> Array[HllEpisodeDriver]:
	var done: Array[HllEpisodeDriver] = []
	var stack: Array = [[] as Array[int]]
	while not stack.is_empty():
		var decisions: Array[int] = stack.pop_back()
		var driver := HllEpisodeDriver.new(decisions, _registry)
		if driver.run():
			done.append(driver)
			continue
		for option in driver.need:
			var longer: Array[int] = decisions.duplicate()
			longer.append(option)
			stack.append(longer)
	return done


func _where(driver: HllEpisodeDriver) -> String:
	return "script %s" % [driver.decisions]


# --- every branch is sound ------------------------------------------------------------------


func test_every_branch_runs_to_the_end_without_a_broken_rule() -> void:
	assert_int(_runs.size()).is_greater(150)
	for driver in _runs:
		(
			assert_array(driver.errors)
			. override_failure_message("%s: %s" % [_where(driver), driver.errors])
			. is_empty()
		)


func test_every_branch_finishes_the_episode_and_closes_its_objective() -> void:
	for driver in _runs:
		(
			assert_bool(driver.state.has_flag(&"ep1_done"))
			. override_failure_message(_where(driver))
			. is_true()
		)
		var state := driver.engine.journal.objective_state(OBJECTIVE)
		(
			assert_bool(state == "done" or state == "failed")
			. override_failure_message(_where(driver))
			. is_true()
		)
		assert_bool(driver.engine.has_pending()).override_failure_message(_where(driver)).is_false()


func test_a_story_never_plays_more_than_a_handful_of_storylets() -> void:
	var longest := 0
	for driver in _runs:
		longest = maxi(longest, driver.played.size())
	# Day, sunset, night (plus a follow-up), dawn, and the next morning.
	assert_int(longest).is_less_equal(6)
	assert_int(longest).is_greater_equal(5)


func test_the_branches_are_the_same_every_time() -> void:
	var again := _enumerate()
	assert_int(again.size()).is_equal(_runs.size())
	for i in _runs.size():
		assert_array(again[i].played).is_equal(_runs[i].played)
		assert_array(again[i].taken).is_equal(_runs[i].taken)


# --- the branches reach different places ---------------------------------------------------------


func test_all_four_outcomes_are_reachable() -> void:
	var seen: Dictionary = {}
	for driver in _runs:
		seen[driver.outcome()] = true
	assert_array(seen.keys()).contains_exactly_in_any_order(
		["triumph", "defeat", "caught", "slept"]
	)


func test_each_outcome_follows_from_what_happened_at_night() -> void:
	for driver in _runs:
		match driver.outcome():
			"caught":
				(
					assert_bool(driver.state.has_flag(&"bedtime_caught"))
					. override_failure_message(_where(driver))
					. is_true()
				)
			"triumph":
				assert_str(driver.battle).override_failure_message(_where(driver)).is_equal("won")
			"defeat":
				assert_str(driver.battle).override_failure_message(_where(driver)).is_equal("lost")
			"slept":
				assert_str(driver.battle).override_failure_message(_where(driver)).is_equal(
					"skipped"
				)


func test_the_next_day_depends_on_how_the_episode_ended() -> void:
	var after: Dictionary = {}
	for driver in _runs:
		var day_after: String = driver.played[driver.played.size() - 1]
		var aftermath := String(driver.state.get_q(&"ep1_aftermath", ""))
		after[aftermath] = day_after
		assert_str(day_after).override_failure_message(_where(driver)).is_equal(
			"ep1_day_after_" + aftermath
		)
	assert_array(after.keys()).contains_exactly_in_any_order(["proud", "wary", "sleepy"])


func test_the_failure_path_is_a_real_ending_with_a_cost() -> void:
	var failures := 0
	for driver in _runs:
		if driver.outcome() in ["caught", "defeat"]:
			failures += 1
			assert_str(String(driver.state.get_q(&"ep1_aftermath"))).is_equal("wary")
	assert_int(failures).is_greater(0)
	var objective_states: Dictionary = {}
	for driver in _runs:
		objective_states[driver.engine.journal.objective_state(OBJECTIVE)] = true
	assert_array(objective_states.keys()).contains_exactly_in_any_order(["done", "failed"])


func test_every_episode_storylet_and_every_choice_is_reached() -> void:
	var fired: Dictionary = {}
	var taken: Dictionary = {}
	for driver in _runs:
		for id in driver.played:
			fired[id] = true
		for pick in driver.taken:
			taken[pick] = true
	for id in _registry.ids(HllContent.KIND_STORYLET):
		if not String(id).begins_with("ep1_"):
			continue
		(
			assert_bool(fired.has(String(id)))
			. override_failure_message("never played: %s" % id)
			. is_true()
		)
		var storylet := _registry.get_resource(HllContent.KIND_STORYLET, id) as HllStorylet
		for i in storylet.choices.size():
			var key := "%s:%d" % [id, i]
			assert_bool(taken.has(key)).override_failure_message("never taken: %s" % key).is_true()


func test_every_narration_line_is_heard_on_some_branch() -> void:
	var heard: Dictionary = {}
	for driver in _runs:
		for id in driver.cue_ids:
			heard[id] = true
	for id in _registry.ids(HllContent.KIND_NARRATION):
		(
			assert_bool(heard.has(String(id)))
			. override_failure_message("never narrated: %s" % id)
			. is_true()
		)


# --- the party can miss the first clue -----------------------------------------------------------


func test_a_party_that_ignored_the_trail_can_still_solve_the_case() -> void:
	var solved := 0
	for driver in _runs:
		if (
			driver.taken.has("ep1_day_sock_trail:2")
			and driver.engine.journal.objective_state(OBJECTIVE) == "done"
		):
			solved += 1
			assert_bool(driver.engine.journal.has_shared_clue(&"ep1_clue_laundry")).is_true()
			assert_bool(driver.engine.journal.has_shared_clue(&"ep1_clue_basket")).is_true()
	assert_int(solved).is_greater(0)


func test_a_party_that_ignored_the_trail_is_offered_the_clue_back() -> void:
	var offered := 0
	for driver in _runs:
		if (
			driver.taken.has("ep1_day_sock_trail:2")
			and driver.taken.has("ep1_sunset_laundry_chat:3")
		):
			offered += 1
			assert_bool(driver.engine.journal.has_shared_clue(&"ep1_clue_crumbs")).is_true()
	assert_int(offered).is_greater(0)


func test_a_party_that_followed_the_trail_is_never_offered_the_catch_up() -> void:
	for driver in _runs:
		if (
			driver.taken.has("ep1_day_sock_trail:0")
			or driver.taken.has("ep1_day_sock_trail_alone:0")
		):
			(
				assert_bool(driver.taken.has("ep1_sunset_laundry_chat:3"))
				. override_failure_message(_where(driver))
				. is_false()
			)


func test_without_the_dog_the_dog_only_clue_is_never_found() -> void:
	for driver in _runs:
		if driver.played.has("ep1_day_sock_trail_alone"):
			(
				assert_bool(
					driver.engine.journal.has_clue(&"ep1_clue_dog_nose", HllEpisodeDriver.CHARACTER)
				)
				. is_false()
			)
			assert_bool(driver.played.has("ep1_day_sock_trail")).is_false()


func test_the_dog_only_clue_is_personal_to_the_character_who_found_it() -> void:
	var checked := 0
	for driver in _runs:
		if driver.engine.journal.has_clue(&"ep1_clue_dog_nose", HllEpisodeDriver.CHARACTER):
			checked += 1
			(
				assert_bool(driver.engine.journal.has_clue(&"ep1_clue_dog_nose", &"someone_else"))
				. is_false()
			)
			assert_bool(driver.state.has_flag(&"clue_ep1_clue_dog_nose")).is_false()
	assert_int(checked).is_greater(0)


# --- the journal as the player sees it -----------------------------------------------------------


func test_no_view_ever_shows_a_clue_the_character_has_not_found() -> void:
	for driver in _runs:
		for view in driver.engine.view(HllEpisodeDriver.CHARACTER):
			assert_int(view["found"]).is_equal((view["clues"] as Array).size())
			for clue: Dictionary in view["clues"]:
				(
					assert_bool(
						driver.engine.journal.has_clue(clue["id"], HllEpisodeDriver.CHARACTER)
					)
					. is_true()
				)
		var stranger := driver.engine.view(&"someone_else")
		for view in stranger:
			for clue: Dictionary in view["clues"]:
				assert_bool(clue["shared"]).override_failure_message(_where(driver)).is_true()
