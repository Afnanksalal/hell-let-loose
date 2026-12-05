extends GdUnitTestSuite
## Funny feedback lines built from parts: deterministic, filled in, and not repeated until
## every combination of a situation has been shown.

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
		var limit := mini(total, int(data.lines["seen_per_situation"]))
		var args := _args_for(situation)
		var shown: Dictionary = {}
		for i in limit:
			var text := fresh.line(StringName(situation), args, 11, "n%d" % i)
			assert_bool(shown.has(text)).is_false()
			shown[text] = true


func test_a_used_up_situation_starts_again() -> void:
	var total := lines.combinations(&"token_reroll")
	for i in total:
		lines.line(&"token_reroll", {}, 2, "a%d" % i)
	assert_int((lines.seen[&"token_reroll"] as Array).size()).is_equal(total)
	var next := lines.line(&"token_reroll", {}, 2, "again")
	assert_str(next).is_not_empty()
	assert_int((lines.seen[&"token_reroll"] as Array).size()).is_equal(1)


func test_the_memory_of_shown_lines_is_bounded_by_the_data() -> void:
	var raw: Dictionary = {}
	for name in HllSocialData.FILE_NAMES:
		var text := FileAccess.get_file_as_string("res://game/data/social/%s.json" % name)
		raw[name] = HllSaveCodec.revive(JSON.parse_string(text))
	raw["texts"]["seen_per_situation"] = 5
	var small := HllSocialData.from_dicts(raw)
	assert_bool(small.is_valid()).is_true()
	var tight := HllSocialLines.new(small)
	for i in 30:
		tight.line(&"keepsake_restore", {"thing": "T"}, 9, "k%d" % i)
		assert_int((tight.seen[&"keepsake_restore"] as Array).size()).is_less_equal(5)
	assert_int((tight.seen[&"keepsake_restore"] as Array).size()).is_equal(5)


func test_an_unknown_situation_gives_no_line() -> void:
	assert_str(lines.line(&"nonsense", {}, 1, "x")).is_empty()
	assert_int(lines.combinations(&"nonsense")).is_equal(0)
	assert_str(lines.render(&"refused", -1, {})).is_empty()
	assert_str(lines.render(&"refused", 9999, {})).is_empty()


func test_the_memory_saves_and_loads_and_drops_codes_that_do_not_fit() -> void:
	for i in 5:
		lines.line(&"refused", {"reason": "r"}, 4, "z%d" % i)
	var saved := lines.to_dict()
	assert_str(HllSchema.validate(saved, HllSocialLines.schema())).is_empty()
	var loaded := HllSocialLines.new(data)
	loaded.load_dict(saved)
	assert_array(loaded.seen[&"refused"]).is_equal(lines.seen[&"refused"])
	var hostile := {"version": 1, "seen": {"refused": [0, 99999, -1], "ghost": [1]}}
	loaded.load_dict(hostile)
	assert_array(loaded.seen[&"refused"]).is_equal([0])
	assert_bool(loaded.seen.has(&"ghost")).is_false()


func test_the_empty_section_is_valid_and_the_schema_rejects_junk() -> void:
	assert_str(HllSchema.validate(HllSocialLines.empty_dict(), HllSocialLines.schema())).is_empty()
	(
		assert_str(HllSchema.validate({"seen": {"refused": ["a"]}}, HllSocialLines.schema()))
		. is_not_empty()
	)
	assert_str(HllSchema.validate({"seen": 3}, HllSocialLines.schema())).is_not_empty()


func test_forget_clears_the_memory() -> void:
	lines.line(&"refused", {"reason": "r"}, 1, "a")
	lines.forget()
	assert_dict(lines.seen).is_empty()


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
