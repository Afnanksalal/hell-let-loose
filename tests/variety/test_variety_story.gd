extends GdUnitTestSuite
## The grammar wired into the story: the narrator's callbacks, the narration pipeline and the
## save section.

var _registry: HllRegistry


func before() -> void:
	_registry = HllContent.load_all()


func test_the_narrator_without_a_grammar_is_unchanged() -> void:
	var state := HllVarietyFixtures.state()
	state.set_q(&"vase_broken", true)
	var a := HllNarrator.callbacks(state, Phase.Id.MORNING)
	var b := HllNarrator.callbacks(state, Phase.Id.MORNING, null)
	assert_array(a).is_equal(b)
	assert_int(a.size()).is_equal(1)


func test_the_narrator_speaks_through_the_grammar() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	state.set_q(&"vase_broken", true)
	var lines := HllNarrator.callbacks(state, Phase.Id.MORNING, variety)
	assert_int(lines.size()).is_equal(1)
	assert_str(lines[0]).is_not_empty()
	assert_bool((lines[0]).contains("{")).is_false()
	assert_str(HllNarrator.narrate(state, Phase.Id.NIGHT, variety)).is_empty()


func test_the_same_rule_never_says_the_same_thing_twice() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	state.set_q(&"cookies_eaten", 3.0)
	var said: Dictionary = {}
	for day in 60:
		state.day_index = day
		var lines := HllNarrator.callbacks(state, Phase.Id.MORNING, variety)
		assert_int(lines.size()).is_equal(1)
		assert_bool(said.has(lines[0])).override_failure_message(lines[0]).is_false()
		said[lines[0]] = true


func test_every_matching_rule_adds_a_line() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	state.set_q(&"vase_broken", true)
	state.set_q(&"night_won", true)
	state.set_q(&"suspicion", 70)
	var lines := HllNarrator.callbacks(state, Phase.Id.MORNING, variety)
	assert_int(lines.size()).is_equal(HllNarrator.callbacks(state, Phase.Id.MORNING).size())
	assert_int(lines.size()).is_greater(2)


func test_a_line_the_pipeline_told_is_never_built_again() -> void:
	var registry := _narration_registry()
	var pipeline := HllNarrationPipeline.new(registry)
	var variety := HllVariety.new(
		HllVarietyFixtures.registry([_one_line_speaker("A fixed line.")]), HllLocale.new()
	)
	pipeline.variety = variety
	var state := HllVarietyFixtures.state()
	var cues := pipeline.play(Phase.Id.DAY, state, HllStoryJournal.new())
	assert_int(cues.size()).is_equal(1)
	var key := "narrator.%d" % "A fixed line.".hash()
	assert_int(variety.novelty.seen_count(&"line", key)).is_equal(1)
	var line := variety.compose(&"narrator", Phase.Id.DAY, state)
	assert_str(line.text).is_equal("A fixed line.")
	assert_bool(line.fresh).is_false()


func test_a_pipeline_without_a_grammar_works_as_before() -> void:
	var pipeline := HllNarrationPipeline.new(_narration_registry())
	var cues := pipeline.play(Phase.Id.DAY, HllVarietyFixtures.state(), HllStoryJournal.new())
	assert_int(cues.size()).is_equal(1)


func test_the_section_name_and_default_are_stable() -> void:
	assert_str(HllVariety.SECTION).is_equal("variety")
	var section := HllVariety.default_section()
	assert_str(HllVariety.problem(section)).is_empty()
	assert_str(HllVariety.problem({})).is_not_empty()
	assert_str(HllVariety.problem(null)).is_not_empty()
	var extra := section.duplicate(true)
	extra["unknown"] = 1
	assert_str(HllVariety.problem(extra)).is_not_empty()


func _narration_registry() -> HllRegistry:
	var told := HllNarrationLine.new()
	told.id = &"fixed_line"
	told.phase = Phase.Id.DAY
	told.text = "A fixed line."
	var registry := HllContent.declare()
	registry.add(HllContent.KIND_NARRATION, told)
	return registry


func _one_line_speaker(text: String) -> HllLinePack:
	var list: Array[Dictionary] = [HllVarietyFixtures.fragment("only", "core", text)]
	return HllVarietyFixtures.pack(&"narrator", list)
