extends GdUnitTestSuite
## HllNovelty: scoring, decay, bounds and the saved form.

const SEED := 8101
const ITERATIONS := 300


func test_unseen_scores_one() -> void:
	var novelty := HllNovelty.new()
	assert_float(novelty.score(&"line", "anything")).is_equal(1.0)
	assert_int(novelty.seen_count(&"line", "anything")).is_equal(0)


func test_mark_lowers_the_score_each_time() -> void:
	var novelty := HllNovelty.new()
	assert_bool(novelty.mark(&"line", "a")).is_true()
	var once := novelty.score(&"line", "a")
	novelty.mark(&"line", "a")
	var twice := novelty.score(&"line", "a")
	assert_float(once).is_equal_approx(0.5, 0.0001)
	assert_float(twice).is_less(once)
	assert_int(novelty.seen_count(&"line", "a")).is_equal(2)
	assert_float(novelty.score(&"line", "b")).is_equal(1.0)
	assert_float(novelty.score(&"other", "a")).is_equal(1.0)


func test_freshness_comes_back_with_the_days() -> void:
	var novelty := HllNovelty.new()
	novelty.mark(&"line", "a")
	var fresh := novelty.score(&"line", "a")
	novelty.set_day(int(HllNovelty.HALF_LIFE_DAYS))
	var later := novelty.score(&"line", "a")
	novelty.set_day(int(HllNovelty.HALF_LIFE_DAYS) * 10)
	var much_later := novelty.score(&"line", "a")
	assert_float(later).is_greater(fresh)
	assert_float(much_later).is_greater(later)
	assert_float(much_later).is_less(1.0)
	assert_int(novelty.seen_count(&"line", "a")).is_equal(1)


func test_the_day_never_goes_backwards() -> void:
	var novelty := HllNovelty.new()
	novelty.set_day(10)
	novelty.set_day(3)
	assert_int(novelty.day()).is_equal(10)
	novelty.set_day(-5)
	assert_int(novelty.day()).is_equal(10)


func test_invalid_kinds_and_keys_are_refused() -> void:
	var novelty := HllNovelty.new()
	assert_bool(novelty.mark(&"Bad Kind", "a")).is_false()
	assert_bool(novelty.mark(&"", "a")).is_false()
	assert_bool(novelty.mark(&"line", "")).is_false()
	assert_bool(novelty.mark(&"line", "x".repeat(HllNovelty.MAX_KEY_LENGTH + 1))).is_false()
	assert_int(novelty.size(&"line")).is_equal(0)
	assert_float(novelty.score(&"Bad Kind", "a")).is_equal(1.0)


func test_a_kind_holds_a_bounded_number_of_keys() -> void:
	var novelty := HllNovelty.new()
	for i in HllNovelty.MAX_KEYS_PER_KIND + 100:
		assert_bool(novelty.mark(&"line", "key_%d" % i)).is_true()
	assert_int(novelty.size(&"line")).is_equal(HllNovelty.MAX_KEYS_PER_KIND)


func test_eviction_drops_the_stalest_key_and_keeps_the_fresh_one() -> void:
	var novelty := HllNovelty.new()
	novelty.mark(&"line", "old")
	novelty.set_day(200)
	for i in HllNovelty.MAX_KEYS_PER_KIND - 1:
		novelty.mark(&"line", "k_%d" % i)
	novelty.mark(&"line", "fresh")
	assert_int(novelty.size(&"line")).is_equal(HllNovelty.MAX_KEYS_PER_KIND)
	assert_int(novelty.seen_count(&"line", "old")).is_equal(0)
	assert_int(novelty.seen_count(&"line", "fresh")).is_equal(1)


func test_the_number_of_kinds_is_bounded() -> void:
	var novelty := HllNovelty.new()
	for i in HllNovelty.MAX_KINDS:
		assert_bool(novelty.mark(StringName("kind_%d" % i), "a")).is_true()
	assert_bool(novelty.mark(&"one_too_many", "a")).is_false()
	assert_bool(novelty.mark(&"kind_0", "b")).is_true()


func test_a_count_stops_at_its_cap() -> void:
	var novelty := HllNovelty.new()
	for i in HllNovelty.MAX_COUNT + 20:
		novelty.mark(&"line", "a")
	assert_int(novelty.seen_count(&"line", "a")).is_equal(HllNovelty.MAX_COUNT)


func test_the_history_survives_a_save() -> void:
	var novelty := HllNovelty.new()
	novelty.set_day(4)
	novelty.mark(&"line", "a")
	novelty.mark(&"line", "a")
	novelty.mark(&"frag", "b")
	var saved := novelty.to_dict()
	assert_str(HllNovelty.problem(saved)).is_empty()
	var text := JSON.stringify(saved)
	var back := HllNovelty.from_dict(JSON.parse_string(text))
	assert_int(back.day()).is_equal(4)
	assert_int(back.seen_count(&"line", "a")).is_equal(2)
	assert_int(back.seen_count(&"frag", "b")).is_equal(1)
	assert_float(back.score(&"line", "a")).is_equal_approx(novelty.score(&"line", "a"), 0.0001)


func test_the_default_section_is_valid_and_empty() -> void:
	var section := HllNovelty.default_section()
	assert_str(HllNovelty.problem(section)).is_empty()
	assert_int(HllNovelty.from_dict(section).size(&"line")).is_equal(0)


func test_damaged_data_loads_what_is_valid() -> void:
	var data := {
		"version": 1,
		"day": 9,
		"seen":
		{
			"line":
			{"good": [2, 5], "bad_pair": [1], "bad_type": "x", "zero": [0, 1], "huge": [999999, 1]},
			"Bad Kind": {"a": [1, 1]},
			"frag": "not a table",
		},
	}
	var back := HllNovelty.from_dict(data)
	assert_int(back.seen_count(&"line", "good")).is_equal(2)
	assert_int(back.seen_count(&"line", "bad_pair")).is_equal(0)
	assert_int(back.seen_count(&"line", "zero")).is_equal(0)
	assert_int(back.seen_count(&"line", "huge")).is_equal(0)
	assert_int(back.size(&"frag")).is_equal(0)
	assert_int(back.day()).is_equal(9)
	assert_str(HllNovelty.problem(data)).is_not_empty()


func test_data_of_the_wrong_kind_gives_an_empty_history() -> void:
	for bad: Variant in [null, 5, "x", [], {"version": 2, "day": 0, "seen": {}}, {"seen": {}}]:
		var back := HllNovelty.from_dict(bad)
		assert_int(back.size(&"line")).is_equal(0)
		assert_int(back.day()).is_equal(0)


func test_oversized_data_is_cut_to_the_limits() -> void:
	var table: Dictionary = {}
	for i in HllNovelty.MAX_KEYS_PER_KIND + 50:
		table["k_%d" % i] = [1, 1]
	var back := HllNovelty.from_dict({"version": 1, "day": 1, "seen": {"line": table}})
	assert_int(back.size(&"line")).is_equal(HllNovelty.MAX_KEYS_PER_KIND)


func test_fuzzed_section_data_never_breaks_the_loader() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var good := HllNovelty.new()
	good.mark(&"line", "a")
	good.mark(&"frag", "b")
	var base := good.to_dict()
	for i in HllFuzz.env_iterations(ITERATIONS):
		var data: Variant = (
			HllFuzz.random_variant(rng)
			if rng.chance(0.3)
			else HllFuzz.mutate_variant(rng, base, 0.3)
		)
		var back := HllNovelty.from_dict(data)
		assert_int(back.size(&"line")).is_less_equal(HllNovelty.MAX_KEYS_PER_KIND)
		var again := HllNovelty.from_dict(back.to_dict())
		assert_str(HllNovelty.problem(back.to_dict())).is_empty()
		assert_int(again.size(&"line")).is_equal(back.size(&"line"))


func test_scores_are_the_same_for_the_same_history() -> void:
	var a := HllNovelty.new()
	var b := HllNovelty.new()
	for novelty in [a, b]:
		novelty.set_day(3)
		novelty.mark(&"line", "x")
		novelty.set_day(9)
		novelty.mark(&"line", "x")
	assert_float(a.score(&"line", "x")).is_equal(b.score(&"line", "x"))
