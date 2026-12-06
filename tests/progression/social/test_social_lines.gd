extends GdUnitTestSuite
## Funny feedback lines built from parts: deterministic, filled in, and not repeated until
## every combination of a situation has been shown, in the campaign's shared novelty history.

var data: HllSocialData
var lines: HllSocialLines


func before_test() -> void:
	data = HllSocialSamples.data()
	lines = HllSocialLines.new(data)


func _args_for(situation: String) -> Dictionary:
	var out: Dictionary = {}
	for name: String in HllSocialData.REQUIRED_LINES[situation]:
		out[name] = "<%s>" % name
	return out


func test_every_situation_renders_with_no_leftover_placeholder() -> void:
	for situation: String in HllSocialData.REQUIRED_LINES:
		var args := _args_for(situation)
		for code in lines.combinations(StringName(situation)):
			var text := lines.render(StringName(situation), code, args)
			assert_str(text).is_not_empty()
			assert_bool(text.contains("{")).is_false()
			assert_bool(text.contains("}")).is_false()


func test_arguments_appear_in_the_line() -> void:
	var text := lines.line(&"keepsake_bond", {"thing": "Soggy Duck", "a": "Ana", "b": "Bo"}, 3, "x")
	assert_str(text).contains("Soggy Duck")
	assert_bool(text.contains("Ana") or text.contains("Bo")).is_true()


func test_a_line_is_deterministic_from_seed_salt_and_memory() -> void:
	var other := HllSocialLines.new(data)
	for i in 20:
		var first := lines.line(&"refused", {"reason": "no"}, 5, "s%d" % i)
		var second := other.line(&"refused", {"reason": "no"}, 5, "s%d" % i)
		assert_str(first).is_equal(second)


func test_different_seeds_give_different_picks() -> void:
	var seen: Dictionary = {}
	for seed_value in 30:
		var fresh := HllSocialLines.new(data)
		seen[fresh.line(&"keepsake_restore", {"thing": "T"}, seed_value, "a")] = true
	assert_int(seen.size()).is_greater(10)


func test_no_line_repeats_until_the_situation_is_used_up() -> void:
	for situation: String in HllSocialData.REQUIRED_LINES:
		var fresh := HllSocialLines.new(data)
		var total := fresh.combinations(StringName(situation))
		var limit := mini(total, 64)
		var args := _args_for(situation)
		var shown: Dictionary = {}
		for i in limit:
			var text := fresh.line(StringName(situation), args, 11, "n%d" % i)
			assert_bool(shown.has(text)).is_false()
			shown[text] = true


func test_a_used_up_situation_starts_again_with_the_stalest_line() -> void:
	var total := lines.combinations(&"token_reroll")
	for i in total:
		lines.line(&"token_reroll", {}, 2, "a%d" % i)
	for code in total:
		var key := HllSocialLines.key_of(&"token_reroll", code)
		assert_int(lines.novelty.seen_count(HllSocialLines.NOVELTY_KIND, key)).is_equal(1)
	var next := lines.line(&"token_reroll", {}, 2, "again")
	assert_str(next).is_not_empty()
	var twice := 0
	for code in total:
		var key := HllSocialLines.key_of(&"token_reroll", code)
		if lines.novelty.seen_count(HllSocialLines.NOVELTY_KIND, key) == 2:
			twice += 1
	assert_int(twice).is_equal(1)


func test_lines_are_marked_in_the_shared_novelty_history() -> void:
	var shared := HllNovelty.new()
	var first := HllSocialLines.new(data, shared)
	var second := HllSocialLines.new(data, shared)
	var shown: Dictionary = {}
	for i in 6:
		shown[first.line(&"refused", {"reason": "r"}, 4, "z")] = true
		shown[second.line(&"refused", {"reason": "r"}, 4, "z")] = true
	assert_int(shown.size()).is_equal(mini(12, first.combinations(&"refused")))
	assert_int(shared.size(HllSocialLines.NOVELTY_KIND)).is_equal(shown.size())


func test_a_saved_history_keeps_the_lines_fresh_after_a_load() -> void:
	var shared := HllNovelty.new()
	var before := HllSocialLines.new(data, shared)
	for i in 5:
		before.line(&"refused", {"reason": "r"}, 4, "z%d" % i)
	var loaded := HllSocialLines.new(data, HllNovelty.from_dict(shared.to_dict()))
	var continued := before.line(&"refused", {"reason": "r"}, 4, "next")
	assert_str(loaded.line(&"refused", {"reason": "r"}, 4, "next")).is_equal(continued)


func test_an_unknown_situation_gives_no_line() -> void:
	assert_str(lines.line(&"nonsense", {}, 1, "x")).is_empty()
	assert_int(lines.combinations(&"nonsense")).is_equal(0)
	assert_str(lines.render(&"refused", -1, {})).is_empty()
	assert_str(lines.render(&"refused", 9999, {})).is_empty()


func test_the_roll_is_stable_and_in_range() -> void:
	assert_int(HllSocialRoll.roll(1, "a")).is_equal(HllSocialRoll.roll(1, "a"))
	assert_int(HllSocialRoll.roll(1, "a")).is_not_equal(HllSocialRoll.roll(2, "a"))
	assert_int(HllSocialRoll.roll(1, "a")).is_not_equal(HllSocialRoll.roll(1, "b"))
	for i in 200:
		assert_int(HllSocialRoll.roll(i, "s")).is_greater_equal(0)
		assert_int(HllSocialRoll.pick(i, "s", 7)).is_between(0, 6)
		assert_int(HllSocialRoll.between(i, "s", 3, 5)).is_between(3, 5)
	assert_int(HllSocialRoll.pick(1, "s", 0)).is_equal(0)
	assert_int(HllSocialRoll.between(1, "s", 5, 5)).is_equal(5)
	assert_int(HllSocialRoll.between(1, "s", 5, 2)).is_equal(5)


func test_the_roll_spreads_evenly() -> void:
	var counts: Array[int] = [0, 0, 0, 0]
	for i in 4000:
		counts[HllSocialRoll.pick(i, "spread", 4)] += 1
	for count in counts:
		assert_int(count).is_between(800, 1200)
