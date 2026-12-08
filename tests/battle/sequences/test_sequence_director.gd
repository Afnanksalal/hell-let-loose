extends GdUnitTestSuite
## The registry of kinds, the director's plan per move, and the save's history of what it
## has played.


func _extra_factory() -> HllFightSequence:
	var made := HllMashSequence.new()
	made.id = &"extra_kind"
	return made


# ---------------------------------------------------------------- registry


func test_the_registry_lists_every_built_in_kind_sorted() -> void:
	var kinds := HllSequenceRegistry.kinds()
	assert_int(kinds.size()).is_greater_equal(8)
	var sorted := kinds.duplicate()
	sorted.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	assert_array(kinds).is_equal(sorted)
	assert_object(HllSequenceRegistry.create(&"nope")).is_null()
	assert_bool(HllSequenceRegistry.has(&"nope")).is_false()


func test_every_move_kind_has_kinds_that_suit_it() -> void:
	for move_kind in 4:
		var suited := HllSequenceRegistry.kinds_for(move_kind)
		assert_int(suited.size()).is_greater_equal(3)
		assert_bool(suited.has(&"rhythm")).is_true()
	assert_array(HllSequenceRegistry.kinds_for(99)).is_empty()


func test_a_new_kind_can_be_added_and_removed() -> void:
	assert_str(HllSequenceRegistry.register(&"extra_kind", _extra_factory, [0])).is_empty()
	assert_bool(HllSequenceRegistry.has(&"extra_kind")).is_true()
	assert_bool(HllSequenceRegistry.kinds_for(0).has(&"extra_kind")).is_true()
	assert_bool(HllSequenceRegistry.kinds_for(1).has(&"extra_kind")).is_false()
	assert_str(HllSequenceRegistry.register(&"extra_kind", _extra_factory)).is_not_empty()
	assert_bool(HllSequenceRegistry.unregister(&"extra_kind")).is_true()
	assert_bool(HllSequenceRegistry.has(&"extra_kind")).is_false()
	assert_bool(HllSequenceRegistry.unregister(&"extra_kind")).is_false()


func test_registering_refuses_bad_ids_and_factories() -> void:
	assert_str(HllSequenceRegistry.register(&"Bad Id", _extra_factory)).is_not_empty()
	assert_str(HllSequenceRegistry.register(&"x", _extra_factory)).is_not_empty()
	assert_str(HllSequenceRegistry.register(&"other_kind", _extra_factory)).is_not_empty()
	assert_str(HllSequenceRegistry.register(&"fine_kind", Callable())).is_not_empty()
	assert_bool(HllSequenceRegistry.unregister(&"mash")).is_false()
	assert_bool(HllSequenceRegistry.has(&"mash")).is_true()
	assert_bool(HllSequenceRegistry.has(&"fine_kind")).is_false()


# ---------------------------------------------------------------- the plan


func test_a_plan_is_the_same_for_the_same_inputs() -> void:
	for round_number in range(1, 9):
		var a := HllSequenceDirector.plan_for_seat(123, round_number, &"baby_a", 0)
		var b := HllSequenceDirector.plan_for_seat(123, round_number, &"baby_a", 0)
		assert_dict(a).is_equal(b)
		assert_bool(HllSequenceRegistry.has(StringName(a["kind"]))).is_true()
		assert_float(float(a["difficulty"])).is_between(0.0, 1.0)


func test_a_seat_meets_every_suited_kind_before_one_repeats() -> void:
	for move_kind in 4:
		var suited := HllSequenceRegistry.kinds_for(move_kind)
		var seen: Dictionary = {}
		for round_number in range(1, suited.size() + 1):
			var plan := HllSequenceDirector.plan_for_seat(55, round_number, &"baby_b", move_kind)
			seen[plan["kind"]] = true
			assert_bool(suited.has(StringName(plan["kind"]))).is_true()
		assert_int(seen.size()).is_equal(suited.size())


func test_seeds_and_seats_change_the_plan() -> void:
	var kinds: Dictionary = {}
	var seeds: Dictionary = {}
	for seed_value in 40:
		var plan := HllSequenceDirector.plan_for_seat(seed_value, 1, &"baby_a", 0)
		kinds[plan["kind"]] = true
		seeds[plan["seed"]] = true
	assert_int(kinds.size()).is_greater(2)
	assert_int(seeds.size()).is_equal(40)
	var a := HllSequenceDirector.plan_for_seat(1, 1, &"baby_a", 0)
	var z := HllSequenceDirector.plan_for_seat(1, 1, &"baby_z", 0)
	assert_int(int(a["seed"])).is_not_equal(int(z["seed"]))


func test_difficulty_rises_with_the_round_and_the_party_and_is_capped() -> void:
	assert_float(HllSequenceDirector.difficulty_for(1, 1)).is_less(
		HllSequenceDirector.difficulty_for(5, 1)
	)
	assert_float(HllSequenceDirector.difficulty_for(1, 1)).is_less(
		HllSequenceDirector.difficulty_for(1, 4)
	)
	assert_float(HllSequenceDirector.difficulty_for(500, 6)).is_equal(1.0)
	assert_float(HllSequenceDirector.difficulty_for(-3, 0)).is_between(0.0, 1.0)


func test_a_plan_builds_a_sequence_and_a_bad_plan_does_not() -> void:
	var plan := HllSequenceDirector.plan_for_seat(9, 2, &"baby_a", 1)
	var sequence := HllSequenceDirector.build(plan, HllSequenceDirector.party_for(&"baby_a"))
	assert_object(sequence).is_not_null()
	assert_int(HllSequenceDirector.key_of(plan)).is_equal(sequence.pattern_key)
	var unknown := {"kind": &"nope", "seed": 1, "difficulty": 0.5}
	var too_hard := {"kind": &"mash", "seed": 1, "difficulty": 9.0}
	assert_object(HllSequenceDirector.build(unknown, [{}])).is_null()
	assert_object(HllSequenceDirector.build(too_hard, [{}])).is_null()
	assert_int(HllSequenceDirector.key_of(unknown)).is_equal(-1)


# ---------------------------------------------------------------- novelty


func test_a_long_save_never_meets_a_pattern_twice() -> void:
	var history := HllSequenceHistory.new()
	var seats: Array[StringName] = [&"baby_a", &"baby_b"]
	var seen: Dictionary = {}
	var repeats := 0
	for night in 30:
		var picked := HllSequenceDirector.fresh_battle_seed(1000 + night, history, seats)
		assert_bool(bool(picked["fresh"])).is_true()
		for round_number in range(1, 7):
			for seat in seats:
				var plan := HllSequenceDirector.plan_for_seat(
					int(picked["seed"]), round_number, seat, round_number % 4
				)
				var key := HllSequenceDirector.key_of(plan)
				if seen.has(key):
					repeats += 1
				seen[key] = true
				HllSequenceDirector.record(history, StringName(plan["kind"]), key)
	assert_int(repeats).is_equal(0)
	assert_int(seen.size()).is_equal(30 * 6 * 2)


func test_fresh_battle_seed_skips_a_seed_whose_patterns_were_played() -> void:
	var history := HllSequenceHistory.new()
	var seats: Array[StringName] = [&"baby_a"]
	var first := HllSequenceDirector.fresh_battle_seed(500, history, seats)
	assert_int(int(first["seed"])).is_equal(500)
	for move_kind in 4:
		var plan := HllSequenceDirector.plan_for_seat(500, 1, &"baby_a", move_kind)
		history.mark_key(HllSequenceDirector.key_of(plan))
	var second := HllSequenceDirector.fresh_battle_seed(500, history, seats)
	assert_int(int(second["seed"])).is_not_equal(500)
	assert_bool(bool(second["fresh"])).is_true()


func test_fresh_battle_seed_gives_up_cleanly_when_everything_is_seen() -> void:
	var history := HllSequenceHistory.new()
	var seats: Array[StringName] = [&"baby_a"]
	for attempt in HllSequenceDirector.MAX_SEED_TRIES:
		for round_number in range(1, HllSequenceDirector.LOOKAHEAD_ROUNDS + 1):
			for move_kind in 4:
				var plan := HllSequenceDirector.plan_for_seat(
					700 + attempt * HllSequenceDirector.SEED_STEP,
					round_number,
					&"baby_a",
					move_kind
				)
				history.mark_key(HllSequenceDirector.key_of(plan))
	var picked := HllSequenceDirector.fresh_battle_seed(700, history, seats)
	assert_bool(bool(picked["fresh"])).is_false()


# ---------------------------------------------------------------- the save section


func test_history_round_trips_through_its_section() -> void:
	var history := HllSequenceHistory.new()
	for key in [5, 9, 4294967295, 0]:
		history.mark_key(key)
	history.note_kind(&"mash")
	history.note_kind(&"dodge")
	var section := history.to_dict()
	assert_str(HllSchema.validate(section, HllSequenceHistory.schema())).is_empty()
	var loaded := HllSequenceHistory.from_dict(JSON.parse_string(JSON.stringify(section)))
	assert_array(loaded.seen).is_equal(history.seen)
	assert_array(loaded.recent_kinds()).is_equal(history.recent_kinds())
	assert_bool(loaded.has_seen(9)).is_true()
	assert_bool(loaded.mark_key(9)).is_false()
	var default := HllSequenceHistory.default_section()
	assert_str(HllSchema.validate(default, HllSequenceHistory.schema())).is_empty()


func test_history_is_bounded_and_forgets_the_oldest() -> void:
	var history := HllSequenceHistory.new()
	for key in HllSequenceHistory.MAX_SEEN + 10:
		history.mark_key(key)
	assert_int(history.seen.size()).is_equal(HllSequenceHistory.MAX_SEEN)
	assert_bool(history.has_seen(0)).is_false()
	assert_bool(history.has_seen(HllSequenceHistory.MAX_SEEN + 9)).is_true()
	for _i in 30:
		history.note_kind(&"mash")
	assert_int(history.recent.size()).is_equal(HllSequenceHistory.MAX_RECENT)


func test_a_damaged_section_gives_an_empty_history_and_a_reason() -> void:
	var bad: Array = [
		null,
		"text",
		7,
		[],
		{},
		{"version": 1},
		{"version": 99, "seen": [], "recent": []},
		{"version": 1, "seen": "x", "recent": []},
		{"version": 1, "seen": [-1], "recent": []},
		{"version": 1, "seen": [1.5], "recent": []},
		{"version": 1, "seen": [4294967296], "recent": []},
		{"version": 1, "seen": [], "recent": ["Bad Id"]},
		{"version": 1, "seen": [], "recent": [], "extra": 1},
		{"version": 1, "seen": range(HllSequenceHistory.MAX_SEEN + 1), "recent": []},
	]
	for section: Variant in bad:
		var problems: Array = []
		var history := HllSequenceHistory.from_dict(section, problems)
		assert_int(history.seen.size()).is_equal(0)
		assert_int(problems.size()).is_equal(1)


func test_random_sections_never_crash_the_loader() -> void:
	var rng := HllTestRng.new(77)
	for _i in 200:
		var value: Variant = HllFuzz.random_variant(rng)
		var history := HllSequenceHistory.from_dict(value)
		assert_int(history.seen.size()).is_less_equal(HllSequenceHistory.MAX_SEEN)
		var mutated: Variant = HllFuzz.mutate_variant(rng, HllSequenceHistory.default_section())
		assert_int(HllSequenceHistory.from_dict(mutated).seen.size()).is_less_equal(
			HllSequenceHistory.MAX_SEEN
		)


# ---------------------------------------------------------------- the words


func test_every_kind_has_a_name_and_a_hint_in_the_shipped_catalogue() -> void:
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	assert_bool(loaded.ok()).is_true()
	for kind in HllSequenceRegistry.kinds():
		var sequence := HllSequenceRegistry.create(kind)
		for key in [sequence.name_key(), sequence.hint_key()]:
			assert_bool(HllSequenceTexts.TEXTS.has(key)).is_true()
			assert_str(loaded.locale.text(key, "")).is_equal(HllSequenceTexts.text(key))
	for key: String in HllSequenceTexts.TEXTS:
		assert_str(loaded.locale.text(key, "")).is_not_empty()
	assert_str(HllSequenceTexts.text("sequence.unknown")).is_equal("sequence.unknown")
	assert_str(HllSequenceTexts.result_key(1.0)).is_equal("sequence.result.perfect")
	assert_str(HllSequenceTexts.result_key(0.7)).is_equal("sequence.result.good")
	assert_str(HllSequenceTexts.result_key(0.4)).is_equal("sequence.result.ok")
	assert_str(HllSequenceTexts.result_key(0.0)).is_equal("sequence.result.miss")
	assert_array(HllContent.check()).is_empty()
