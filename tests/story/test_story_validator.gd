# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The static story check: shipped content is clean, and each rule it enforces fires on
## content that breaks it.

const DAY := Phase.Id.DAY
const SUNSET := Phase.Id.SUNSET
const NIGHT := Phase.Id.NIGHT
const DAWN := Phase.Id.DAWN

var fx := HllStoryFixtures


func _problems(
	extra: Array, clues: Array = [], objectives: Array = [], lines: Array = []
) -> Array[String]:
	var all: Array = HllStoryFixtures.floor_storylets()
	all.append_array(extra)
	return HllStoryValidator.validate(
		HllStoryFixtures.registry(all, clues, objectives, lines), false
	)


func _assert_flagged(problems: Array[String], needle: String) -> void:
	(
		assert_bool(HllStoryFixtures.has_problem(problems, needle))
		. override_failure_message(
			"expected a problem containing '%s', got %s" % [needle, problems]
		)
		. is_true()
	)


# --- shipped content ----------------------------------------------------------


func test_shipped_content_has_no_problems() -> void:
	assert_array(HllContent.check()).is_empty()


func test_the_floor_fixture_alone_is_clean() -> void:
	assert_array(_problems([])).is_empty()


func test_validation_is_repeatable_and_order_independent() -> void:
	var first := HllStoryValidator.validate(HllContent.load_all())
	var second := HllStoryValidator.validate(HllContent.load_all())
	assert_array(first).is_equal(second)


# --- prerequisites that cannot be met ----------------------------------------------


func test_a_flag_that_is_needed_and_forbidden_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[],
		[
			HllStoryFixtures.cond(&"dog_friend", "flag"),
			HllStoryFixtures.cond(&"dog_friend", "not_flag")
		]
	)
	_assert_flagged(_problems([s]), "needs and forbids 'dog_friend'")


func test_a_counter_range_with_no_value_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[],
		[
			HllStoryFixtures.cond(&"suspicion", ">=", 50),
			HllStoryFixtures.cond(&"suspicion", "<=", 20)
		]
	)
	_assert_flagged(_problems([s]), "must be at least 50 and at most 20")


func test_a_counter_that_can_never_reach_the_limit_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a", DAY, [], [HllStoryFixtures.cond(&"haunt_level", ">=", 50)]
	)
	_assert_flagged(_problems([s]), "can never reach 50")


func test_two_different_equals_are_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[],
		[
			HllStoryFixtures.cond(&"night_enemy", "==", &"sock_monster"),
			HllStoryFixtures.cond(&"night_enemy", "==", &"haunted_mobile")
		]
	)
	_assert_flagged(_problems([s]), "equal two values")


func test_rival_flags_needed_together_are_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		NIGHT,
		[],
		[HllStoryFixtures.cond(&"night_won", "flag"), HllStoryFixtures.cond(&"night_lost", "flag")]
	)
	_assert_flagged(_problems([s]), "needs rival flags night_won, night_lost together")


func test_a_choice_whose_conditions_clash_with_the_storylet_is_flagged() -> void:
	var s := (
		HllStoryFixtures
		. storylet(
			&"a",
			DAY,
			[
				HllStoryFixtures.choice("ok"),
				HllStoryFixtures.choice(
					"never", [], [HllStoryFixtures.cond(&"dog_friend", "not_flag")]
				),
			],
			[HllStoryFixtures.cond(&"dog_friend", "flag")]
		)
	)
	_assert_flagged(_problems([s]), "storylet 'a' choice 1: needs and forbids 'dog_friend'")


func test_every_choice_hidden_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[HllStoryFixtures.choice("hidden", [], [HllStoryFixtures.cond(&"dog_friend", "flag")])]
	)
	_assert_flagged(_problems([s]), "every choice is hidden")


# --- declared qualities and value types ---------------------------------------------


func test_an_undeclared_quality_is_flagged_in_conditions_and_effects() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[HllStoryFixtures.choice("x", [HllStoryFixtures.set_flag(&"typo_flag")])],
		[HllStoryFixtures.cond(&"typo_cond", "flag")]
	)
	var problems := _problems([s])
	_assert_flagged(problems, "reads undeclared quality 'typo_cond'")
	_assert_flagged(problems, "writes undeclared quality 'typo_flag'")


func test_wrong_value_types_are_flagged() -> void:
	var s := (
		HllStoryFixtures
		. storylet(
			&"a",
			DAY,
			[
				(
					HllStoryFixtures
					. choice(
						"x",
						[
							HllStoryFixtures.set_flag(&"dog_friend", 3),
							HllStoryFixtures.set_flag(&"suspicion", 500),
							HllStoryFixtures.add(&"dog_friend", 1.0),
							HllStoryFixtures.set_flag(&"night_enemy", &"dragon"),
							HllStoryFixtures.add(&"suspicion", 1000.0),
						]
					)
				)
			]
		)
	)
	var problems := _problems([s])
	_assert_flagged(problems, "flag 'dog_friend' is set to a non-boolean")
	_assert_flagged(problems, "'suspicion' is set outside 0..100")
	_assert_flagged(problems, "'add' needs a counter")
	_assert_flagged(problems, "'night_enemy' cannot be 'dragon'")
	_assert_flagged(problems, "changes by more than its whole range")


func test_unknown_ops_and_fields_are_flagged() -> void:
	var odd := {
		"label": "x",
		"effects": [{"quality": &"dog_friend", "op": "toggle", "value": true}],
		"surprise": 1
	}
	var s := HllStoryFixtures.storylet(
		&"a", DAY, [odd], [{"quality": &"dog_friend", "op": "~=", "value": 1}]
	)
	var problems := _problems([s])
	_assert_flagged(problems, "effect op 'toggle' is unknown")
	_assert_flagged(problems, "unknown field 'surprise'")
	_assert_flagged(problems, "condition op '~=' is unknown")


func test_only_the_game_may_set_a_night_result() -> void:
	var s := HllStoryFixtures.storylet(
		&"a", NIGHT, [HllStoryFixtures.choice("x", [HllStoryFixtures.set_flag(&"night_won")])]
	)
	_assert_flagged(_problems([s]), "only the game may set 'night_won'")


func test_clearing_a_night_result_is_allowed() -> void:
	var s := HllStoryFixtures.storylet(
		&"a", DAWN, [HllStoryFixtures.choice("x", [HllStoryFixtures.set_flag(&"night_won", false)])]
	)
	assert_bool(HllStoryFixtures.has_problem(_problems([s]), "night_won")).is_false()


# --- contradictory outcomes ----------------------------------------------------------


func test_a_choice_that_sets_rival_flags_together_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[
			HllStoryFixtures.choice(
				"x",
				[
					HllStoryFixtures.set_flag(&"night_opened"),
					HllStoryFixtures.set_flag(&"bedtime_caught")
				]
			)
		]
	)
	var problems := _problems([s])
	_assert_flagged(problems, "sets bedtime_caught and night_opened true together")
	_assert_flagged(problems, "only the game may set 'bedtime_caught'")


func test_a_choice_that_writes_one_quality_two_ways_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[
			HllStoryFixtures.choice(
				"x",
				[
					HllStoryFixtures.set_flag(&"dog_friend", true),
					HllStoryFixtures.set_flag(&"dog_friend", false)
				]
			)
		]
	)
	_assert_flagged(_problems([s]), "sets 'dog_friend' to both true and false")


func test_a_choice_that_completes_and_fails_one_objective_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[
			HllStoryFixtures.choice(
				"x",
				[],
				[],
				&"",
				[
					HllStoryFixtures.journal("open", &"o"),
					HllStoryFixtures.journal("complete", &"o"),
					HllStoryFixtures.journal("fail", &"o")
				]
			)
		]
	)
	var problems := _problems([s], [], [HllStoryFixtures.objective(&"o", 0)])
	_assert_flagged(problems, "both completes and fails objective 'o'")


# --- follow-ups ----------------------------------------------------------------------


func test_a_follow_up_loop_is_flagged() -> void:
	var a := HllStoryFixtures.storylet(&"a", DAY, [HllStoryFixtures.choice("x", [], [], &"b")])
	var b := HllStoryFixtures.storylet(&"b", DAY, [HllStoryFixtures.choice("y", [], [], &"a")])
	var problems := _problems([a, b])
	_assert_flagged(problems, "storylet 'a': follow-ups lead back to it")
	_assert_flagged(problems, "storylet 'b': follow-ups lead back to it")


func test_a_follow_up_in_another_phase_is_flagged() -> void:
	var a := HllStoryFixtures.storylet(&"a", DAY, [HllStoryFixtures.choice("x", [], [], &"b")])
	var b := HllStoryFixtures.storylet(&"b", NIGHT)
	_assert_flagged(_problems([a, b]), "follow-up 'b' is in another phase")


func test_a_follow_up_that_needs_what_the_choice_clears_is_flagged() -> void:
	var a := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[HllStoryFixtures.choice("x", [HllStoryFixtures.set_flag(&"dog_friend", false)], [], &"b")]
	)
	var b := HllStoryFixtures.storylet(
		&"b", DAY, [], [HllStoryFixtures.cond(&"dog_friend", "flag")]
	)
	_assert_flagged(
		_problems([a, b]), "follow-up 'b' needs 'dog_friend' flag, which this choice rules out"
	)


# --- participants --------------------------------------------------------------------


func test_a_participant_without_a_fallback_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(&"a", DAY)
	s.participants = [&"dog"]
	_assert_flagged(_problems([s]), "needs a fallback for when dog is away")


func test_an_undeclared_participant_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(&"a", DAY)
	s.participants = [&"unicorn"]
	_assert_flagged(_problems([s]), "participant 'unicorn' is not declared")


func test_a_fallback_without_participants_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(&"a", DAY)
	s.fallback_id = &"floor_0"
	_assert_flagged(_problems([s]), "has a fallback but no participants")


func test_a_fallback_in_another_phase_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(&"a", DAY)
	s.participants = [&"dog"]
	s.fallback_id = &"floor_2"
	_assert_flagged(_problems([s]), "fallback 'floor_2' is in another phase")


func test_fallbacks_that_never_reach_a_free_storylet_are_flagged() -> void:
	var a := HllStoryFixtures.storylet(&"a", DAY)
	a.participants = [&"dog"]
	a.fallback_id = &"b"
	var b := HllStoryFixtures.storylet(&"b", DAY)
	b.participants = [&"mom"]
	b.fallback_id = &"a"
	var problems := _problems([a, b])
	_assert_flagged(
		problems, "storylet 'a': its fallbacks never reach a storylet that needs nobody"
	)
	_assert_flagged(problems, "points back at it")


func test_a_fallback_chain_that_ends_free_is_accepted() -> void:
	var a := HllStoryFixtures.storylet(&"a", DAY)
	a.participants = [&"dog"]
	a.fallback_id = &"b"
	var b := HllStoryFixtures.storylet(&"b", DAY)
	b.participants = [&"mom"]
	b.fallback_id = &"floor_0"
	assert_array(_problems([a, b])).is_empty()


# --- clues, objectives and narration ----------------------------------------------------


func test_a_clue_nobody_discovers_is_flagged() -> void:
	var problems := _problems([], [HllStoryFixtures.clue(&"c", &"")])
	_assert_flagged(problems, "clue 'c': no choice discovers it")


func test_an_objective_nobody_opens_or_closes_is_flagged() -> void:
	var problems := _problems([], [], [HllStoryFixtures.objective(&"o", 0)])
	_assert_flagged(problems, "objective 'o': no choice opens it")
	_assert_flagged(problems, "nothing completes or fails it")


func test_an_objective_that_needs_more_clues_than_exist_is_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[
			HllStoryFixtures.choice(
				"x",
				[],
				[],
				&"",
				[
					HllStoryFixtures.journal("open", &"o"),
					HllStoryFixtures.journal("fail", &"o"),
					HllStoryFixtures.journal("discover", &"c")
				]
			)
		]
	)
	var problems := _problems(
		[s], [HllStoryFixtures.clue(&"c", &"o")], [HllStoryFixtures.objective(&"o", 3)]
	)
	_assert_flagged(problems, "needs 3 clues but only 1 point at it")


func test_journal_entries_naming_unknown_ids_are_flagged() -> void:
	var s := HllStoryFixtures.storylet(
		&"a",
		DAY,
		[
			HllStoryFixtures.choice(
				"x",
				[],
				[],
				&"",
				[
					HllStoryFixtures.journal("discover", &"nope"),
					HllStoryFixtures.journal("open", &"nada"),
					HllStoryFixtures.journal("shrug", &"o")
				]
			)
		]
	)
	var problems := _problems([s])
	_assert_flagged(problems, "discovers unknown clue 'nope'")
	_assert_flagged(problems, "opens unknown objective 'nada'")
	_assert_flagged(problems, "journal op 'shrug' is unknown")


func test_narration_problems_are_flagged() -> void:
	var needs_choice := HllStoryFixtures.line(&"l1", DAY, "You said {choice}.")
	var bad_index := HllStoryFixtures.line(&"l2", DAY, "x", {"storylet": &"floor_0", "index": 9})
	var empty := HllStoryFixtures.line(&"l3", DAY, " ")
	var problems := _problems([], [], [], [needs_choice, bad_index, empty])
	_assert_flagged(problems, "{choice} needs an after_choice")
	_assert_flagged(problems, "after_choice names a choice that does not exist")
	_assert_flagged(problems, "narration 'l3': text is empty")


# --- the day cycle (exploration) ---------------------------------------------------------


func _explore(extra: Array) -> Array[String]:
	var all: Array = HllStoryFixtures.floor_storylets()
	all.append_array(extra)
	return HllStoryValidator.validate(HllStoryFixtures.registry(all))


func test_a_branch_that_leaves_the_night_open_into_a_caught_bedtime_is_found() -> void:
	# Opens the night and never clears it: the next sunset can be caught while it is still open.
	var opener := HllStoryFixtures.storylet(
		&"opener",
		NIGHT,
		[HllStoryFixtures.choice("go", [HllStoryFixtures.set_flag(&"night_opened")])],
		[],
		5
	)
	var problems := _explore([opener])
	_assert_flagged(
		problems, "being caught at bedtime can leave bedtime_caught and night_opened true together"
	)


func test_clearing_the_night_at_dawn_makes_the_same_content_clean() -> void:
	var opener := HllStoryFixtures.storylet(
		&"opener",
		NIGHT,
		[HllStoryFixtures.choice("go", [HllStoryFixtures.set_flag(&"night_opened")])],
		[],
		5
	)
	var clear := HllStoryFixtures.storylet(
		&"clear",
		DAWN,
		[HllStoryFixtures.choice("up", [HllStoryFixtures.set_flag(&"night_opened", false)])],
		[],
		5
	)
	assert_array(_explore([opener, clear])).is_empty()


func test_a_phase_with_nothing_guaranteed_is_found() -> void:
	var only_conditional := HllStoryFixtures.storylet(
		&"cond", NIGHT, [], [HllStoryFixtures.cond(&"dog_friend", "flag")]
	)
	var reg := HllStoryFixtures.registry(
		[
			only_conditional,
			HllStoryFixtures.storylet(&"d", DAY),
			HllStoryFixtures.storylet(&"s", SUNSET),
			HllStoryFixtures.storylet(&"w", DAWN)
		]
	)
	var problems := HllStoryValidator.validate(reg)
	_assert_flagged(problems, "Night can have nothing guaranteed to play")


func test_an_episode_that_can_reach_dawn_open_is_found() -> void:
	var stalls := HllStoryFixtures.storylet(
		&"stalls",
		DAWN,
		[HllStoryFixtures.choice("meh")],
		[
			HllStoryFixtures.cond(&"ep1_started", "flag"),
			HllStoryFixtures.cond(&"ep1_done", "not_flag")
		],
		30
	)
	var problems := HllStoryValidator.validate(HllStoryFixtures.shipped_plus([stalls]))
	_assert_flagged(
		problems,
		"episode 'ep1_started' can reach Dawn with 'stalls' choice 0, which leaves it open"
	)


func test_a_story_that_says_so_when_nobody_can_stand_in_is_found() -> void:
	var needs_dog := HllStoryFixtures.storylet(&"needs_dog", DAWN, [], [], 40)
	needs_dog.participants = [&"dog"]
	needs_dog.fallback_id = &"blocked"
	var blocked := HllStoryFixtures.storylet(&"blocked", DAWN, [], [], 39)
	blocked.participants = [&"mom"]
	blocked.fallback_id = &"needs_dog"
	var problems := _explore([needs_dog, blocked])
	_assert_flagged(problems, "its fallbacks never reach a storylet that needs nobody")


func test_exploration_stays_inside_its_budget_on_shipped_content() -> void:
	var started := Time.get_ticks_msec()
	assert_array(HllStoryValidator.validate(HllContent.load_all())).is_empty()
	# Not a performance test: only a guard against an exploration that has run away.
	assert_int(Time.get_ticks_msec() - started).is_less(60000)
