extends GdUnitTestSuite
## Each season the grown-ups of the past generation fade a little: presence, lines and help
## shrink, while their memory stays in the world and only cosmetics carry between generations.

var catalogue: HllStageCatalogue
var config: HllElderConfig
var book: HllStageBook


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	config = HllStageSamples.elders()
	var payload := HllStageSamples.finished_payload_with([&"bea", &"cy", &"di", &"ed", &"flo"])
	var legacy := HllLegacy.from_dict(payload["legacy"])
	legacy.register_actor(&"gus", 0)
	legacy.stages[&"gus"] = {"stage": 1, "since_day": 2}
	payload["legacy"] = legacy.to_dict()
	book = HllElderCast.derive(HllSaveCodec.plain_data(payload), null, catalogue, config)


func _elder(role: StringName) -> HllElder:
	for elder in book.elder_list():
		if elder.role == role:
			return elder
	return null


func _advance(days: int) -> CampaignState:
	var state := CampaignState.new()
	state.day_index = days
	book.end_day(state, config)
	return state


func test_a_new_elder_is_fully_present() -> void:
	var parent := _elder(HllElderConfig.ROLE_PARENT)
	assert_float(parent.presence(config)).is_equal(1.0)
	assert_int(parent.lines_per_day(config)).is_equal(config.lines_of(&"parent"))
	assert_float(parent.help(config)).is_equal(config.help_of(&"parent"))


func test_presence_falls_a_little_each_season() -> void:
	var parent := _elder(HllElderConfig.ROLE_PARENT)
	var last := 1.0
	for season in range(1, 8):
		_advance(season * config.season_days)
		var now := parent.presence(config)
		assert_float(now).is_less(last)
		assert_float(last - now).is_equal_approx(config.fade_of(&"parent"), 0.0001)
		last = now


func test_neighbours_fade_faster_than_parents() -> void:
	_advance(config.season_days * 4)
	assert_float(_elder(HllElderConfig.ROLE_NEIGHBOUR).presence(config)).is_less(
		_elder(HllElderConfig.ROLE_PARENT).presence(config)
	)


func test_lines_and_help_shrink_with_presence_and_end_at_zero() -> void:
	var parent := _elder(HllElderConfig.ROLE_PARENT)
	var lines_last := parent.lines_per_day(config)
	var help_last := parent.help(config)
	var lines_dropped := false
	for season in range(1, 40):
		_advance(season * config.season_days)
		var lines := parent.lines_per_day(config)
		var help := parent.help(config)
		assert_int(lines).is_less_equal(lines_last)
		assert_float(help).is_less_equal(help_last)
		lines_dropped = lines_dropped or lines < lines_last
		lines_last = lines
		help_last = help
	assert_bool(lines_dropped).is_true()
	assert_float(parent.presence(config)).is_equal(0.0)
	assert_int(parent.lines_per_day(config)).is_equal(0)
	assert_float(parent.help(config)).is_equal(0.0)
	assert_bool(parent.is_active(config)).is_false()


func test_a_present_elder_always_has_at_least_one_line_to_say() -> void:
	var neighbour := _elder(HllElderConfig.ROLE_NEIGHBOUR)
	for season in range(0, 12):
		_advance(season * config.season_days)
		if neighbour.is_active(config):
			assert_int(neighbour.lines_per_day(config)).is_greater_equal(1)


func test_memory_stays_while_everything_else_fades() -> void:
	var parent := _elder(HllElderConfig.ROLE_PARENT)
	var known := parent.known_for.duplicate()
	var remembered := parent.remembered.duplicate()
	var traits := parent.traits.duplicate()
	_advance(config.season_days * 200)
	assert_bool(parent.is_active(config)).is_false()
	assert_array(parent.known_for).is_equal(known)
	assert_array(parent.remembered).is_equal(remembered)
	assert_dict(parent.traits).is_equal(traits)
	assert_array(remembered).is_not_empty()
	var line := HllElderVoice.echo_line(parent, config, 7, 3)
	assert_str(line).contains(parent.display_name())


func test_a_faded_elder_says_nothing_but_the_world_still_remembers_them() -> void:
	var parent := _elder(HllElderConfig.ROLE_PARENT)
	_advance(config.season_days * 200)
	var lines := HllElderVoice.lines_for_day(parent, book, config, catalogue, 1, 500)
	assert_array(lines).is_empty()
	assert_str(HllElderVoice.echo_line(parent, config, 1, 500)).is_not_empty()
	assert_dict(HllStageParty.elder_help(book, config)).is_empty()
	assert_int(book.active_elders(config).size()).is_equal(0)
	assert_int(book.elder_list().size()).is_equal(7)


func test_an_echo_from_the_start_has_no_presence_but_a_world_line() -> void:
	var echo := _elder(HllElder.ROLE_ECHO)
	assert_object(echo).is_not_null()
	assert_float(echo.presence(config)).is_equal(0.0)
	assert_int(echo.lines_per_day(config)).is_equal(0)
	assert_str(HllElderVoice.echo_line(echo, config, 1, 1)).is_not_empty()


func test_only_cosmetics_carry_and_they_name_their_generation() -> void:
	var payload := HllStageSamples.finished_payload_with([&"bea"])
	var next := HllInheritance.load_default().next_payload(
		HllSaveCodec.plain_data(payload), &"preserve", {}
	)
	for heirloom: Dictionary in next["legacy"]["heirlooms"]:
		assert_int(heirloom["generation"]).is_equal(1)
	for section: String in ["progression", "items", "memory", "habits"]:
		var text := JSON.stringify(HllSaveCodec.plain_data(next[section]))
		assert_str(text).not_contains("bea")
		assert_str(text).not_contains("elder")
	assert_dict(next["progression"]["balances"]).is_equal({"nightmare_essence": 0, "toy_parts": 0})
	for key: String in book.to_dict()["elders"]["bea"]:
		(
			assert_bool(
				["role", "origin_generation", "traits", "known_for", "remembered", "seasons"].has(
					key
				)
			)
			. is_true()
		)


func test_the_elders_add_no_power_to_the_party() -> void:
	var rules := HllAgeRules.load_default()
	var alone := HllStageParty.resolve(catalogue, rules, {&"kid_a": 0})
	var before := alone.members.duplicate(true)
	HllStageParty.elder_help(book, config)
	var again := HllStageParty.resolve(catalogue, rules, {&"kid_a": 0})
	assert_dict(again.members).is_equal(before)
	var help := HllStageParty.elder_help(book, config)
	for id: StringName in help:
		assert_float(help[id]).is_between(0.0, 1.0)


func test_the_fade_is_the_same_whether_days_are_played_one_by_one_or_skipped() -> void:
	var stepped := HllElderCast.derive(
		HllSaveCodec.plain_data(HllStageSamples.finished_payload_with([&"bea"])),
		null,
		catalogue,
		config
	)
	var state := CampaignState.new()
	for day in range(1, config.season_days * 5 + 3):
		state.day_index = day
		stepped.end_day(state, config)
	var jumped := HllElderCast.derive(
		HllSaveCodec.plain_data(HllStageSamples.finished_payload_with([&"bea"])),
		null,
		catalogue,
		config
	)
	state.day_index = config.season_days * 5 + 2
	jumped.end_day(state, config)
	assert_dict(stepped.to_dict()["elders"]).is_equal(jumped.to_dict()["elders"])
	assert_int(stepped.last_season).is_equal(5)


func test_seeded_random_play_never_raises_presence_or_loses_memory() -> void:
	var rng := HllTestRng.new(154)
	var memories: Dictionary = {}
	for elder in book.elder_list():
		memories[elder.id] = elder.remembered.duplicate()
	var last: Dictionary = {}
	var state := CampaignState.new()
	for step in 200:
		state.day_index += rng.int_in(0, 9)
		book.end_day(state, config)
		for elder in book.elder_list():
			var now := elder.presence(config)
			assert_float(now).is_between(0.0, 1.0)
			if last.has(elder.id):
				assert_float(now).is_less_equal(float(last[elder.id]))
			last[elder.id] = now
			assert_array(elder.remembered).is_equal(memories[elder.id])
