extends GdUnitTestSuite
## Journal and quality callbacks in the narrator.


func test_broken_vase_is_mocked_in_the_morning() -> void:
	var state := CampaignState.new()
	state.set_q(&"vase_broken", true)
	var lines := HllNarrator.callbacks(state, Phase.Id.MORNING)
	assert_int(lines.size()).is_equal(1)
	assert_str(lines[0]).contains("vase")


func test_nothing_to_say_is_empty() -> void:
	assert_array(HllNarrator.callbacks(CampaignState.new(), Phase.Id.MORNING)).is_empty()
	assert_str(HllNarrator.narrate(CampaignState.new(), Phase.Id.DAY)).is_empty()


func test_callbacks_follow_the_phase() -> void:
	var state := CampaignState.new()
	state.set_q(&"vase_broken", true)
	assert_array(HllNarrator.callbacks(state, Phase.Id.NIGHT)).is_empty()


func test_journal_fired_callback() -> void:
	var state := CampaignState.new()
	assert_array(HllNarrator.callbacks(state, Phase.Id.DAY)).is_empty()
	state.log_event(HllStorySelector.JOURNAL_STORYLET, &"day_vase_wobble")
	assert_int(HllNarrator.callbacks(state, Phase.Id.DAY).size()).is_equal(1)


func test_callbacks_are_deterministic_and_substituted() -> void:
	var state := CampaignState.new()
	state.rng_seed = 9
	state.set_q(&"cookies_eaten", 3.0)
	var a := HllNarrator.callbacks(state, Phase.Id.MORNING)
	var b := HllNarrator.callbacks(state, Phase.Id.MORNING)
	assert_array(a).is_equal(b)
	for line in a:
		assert_bool(line.contains("{")).is_false()
