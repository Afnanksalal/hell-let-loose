extends GdUnitTestSuite
## The comedy is built from parts: each stage has its own voice, nothing is told twice until
## the pool is used up, and the same seed gives the same lines.

var catalogue: HllStageCatalogue
var config: HllElderConfig


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	config = HllStageSamples.elders()


func test_each_stage_tells_many_lines_in_its_own_voice() -> void:
	var book := HllStageBook.new()
	var first_words: Dictionary = {}
	for i in catalogue.count():
		var profile := catalogue.at(i)
		assert_int(HllStageVoice.pool_size(profile)).is_greater_equal(100)
		var line := HllStageVoice.line(profile, book, 1, 1)
		assert_str(line).is_not_empty()
		first_words[line] = true
	assert_int(first_words.size()).is_equal(catalogue.count())


func test_a_line_is_never_repeated_until_the_pool_is_used_up() -> void:
	var rng := HllTestRng.new(152)
	for i in catalogue.count():
		var profile := catalogue.at(i)
		var book := HllStageBook.new()
		var seen: Dictionary = {}
		var pool := HllStageVoice.pool_size(profile)
		for n in pool:
			var line := HllStageVoice.line(profile, book, rng.int_in(0, 99999), n, 0)
			(
				assert_bool(seen.has(line))
				. override_failure_message("%s repeated: %s" % [profile.id, line])
				. is_false()
			)
			seen[line] = true
		assert_int(seen.size()).is_equal(pool)


func test_when_the_pool_is_used_up_the_stage_starts_over() -> void:
	var profile := catalogue.at(0)
	var book := HllStageBook.new()
	var pool := HllStageVoice.pool_size(profile)
	for n in pool + 5:
		assert_str(HllStageVoice.line(profile, book, 4, n)).is_not_empty()


func test_the_same_seed_gives_the_same_line() -> void:
	var profile := catalogue.at(3)
	var a := HllStageVoice.line(profile, HllStageBook.new(), 77, 12)
	var b := HllStageVoice.line(profile, HllStageBook.new(), 77, 12)
	var other := HllStageVoice.line(profile, HllStageBook.new(), 78, 12)
	assert_str(a).is_equal(b)
	assert_str(other).is_not_empty()


func test_a_hundred_days_tell_a_hundred_different_lines() -> void:
	var profile := catalogue.at(2)
	var book := HllStageBook.new()
	var seen: Dictionary = {}
	for day in 100:
		seen[HllStageVoice.line(profile, book, 9, day)] = true
	assert_int(seen.size()).is_equal(100)


func test_lines_use_the_localized_text_when_there_is_one() -> void:
	var profile := catalogue.at(0)
	var locale := HllLocale.new()
	var strings: Dictionary = {}
	for i in profile.openers.size():
		strings[HllStageProfile.key(profile.id, "tone", "opener_%d" % i, "text")] = "OPENER"
	locale.set_strings(&"xx", strings)
	var line := HllStageVoice.line(profile, HllStageBook.new(), 1, 1, 0, locale)
	assert_str(line).starts_with("OPENER ")


func test_elders_speak_in_the_voice_of_who_they_were() -> void:
	var book := HllStageBook.new()
	var elder := _elder(&"mischief", [&"prank_back"])
	var line := HllElderVoice.lines_for_day(elder, book, config, catalogue, 3, 1)[0]
	assert_str(line.to_lower()).contains("prank back")
	var other := _elder(&"order", [&"pay_bills"])
	var second := HllElderVoice.lines_for_day(other, book, config, catalogue, 3, 1)[0]
	assert_str(second.to_lower()).contains("pay the bills")
	assert_str(second).is_not_equal(line)


func test_an_elder_does_not_repeat_a_line_within_the_pool() -> void:
	var elder := _elder(&"warmth", [&"cook_dinner", &"tell_story"])
	var book := HllStageBook.new()
	var pool := HllElderVoice.pool_size(elder, config)
	assert_int(pool).is_equal(4 * 4 * 4 * 2)
	var seen: Dictionary = {}
	for day in 30:
		for line in HllElderVoice.lines_for_day(elder, book, config, catalogue, 5, day):
			assert_bool(seen.has(line)).is_false()
			seen[line] = true
	assert_int(seen.size()).is_equal(30 * config.lines_of(&"parent"))


func test_an_elder_says_no_more_lines_a_day_than_their_presence_allows() -> void:
	var elder := _elder(&"wit", [&"tell_story"])
	var book := HllStageBook.new()
	assert_int(HllElderVoice.lines_for_day(elder, book, config, catalogue, 1, 1).size()).is_equal(
		config.lines_of(&"parent")
	)
	elder.seasons = 9
	var fewer := HllElderVoice.lines_for_day(elder, book, config, catalogue, 1, 2).size()
	assert_int(fewer).is_less(config.lines_of(&"parent"))
	assert_int(fewer).is_greater(0)


func test_an_elder_with_nothing_known_says_nothing() -> void:
	var elder := _elder(&"wit", [])
	(
		assert_array(
			HllElderVoice.lines_for_day(elder, HllStageBook.new(), config, catalogue, 1, 1)
		)
		. is_empty()
	)
	assert_int(HllElderVoice.pool_size(elder, config)).is_equal(4 * 4 * 4)


func _elder(trait_id: StringName, known: Array[StringName]) -> HllElder:
	var elder := HllElder.new()
	elder.id = &"max"
	elder.role = HllElderConfig.ROLE_PARENT
	for each in HllStageProfile.TRAITS:
		elder.traits[each] = 90 if each == trait_id else 10
	elder.known_for = known
	return elder
