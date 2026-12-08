extends GdUnitTestSuite
## The grammar: composing, slots, callbacks, moods, gags, localization and the saved section.

var _registry: HllRegistry


func before() -> void:
	_registry = HllContent.load_all()


func _small(packs: Array[HllLinePack]) -> HllVariety:
	return HllVariety.new(HllVarietyFixtures.registry(packs), HllLocale.new())


func _frag(
	id: String, role: String, text: String, extra: Dictionary = {}, tone: String = "dry"
) -> Dictionary:
	return HllVarietyFixtures.fragment(id, role, text, extra, tone)


# --- composing --------------------------------------------------------------------


func test_a_speaker_composes_a_line_with_its_name_tag() -> void:
	var variety := HllVariety.new(_registry)
	var line := variety.compose(&"dog", Phase.Id.DAY, HllVarietyFixtures.state())
	assert_object(line).is_not_null()
	assert_str(line.text).is_not_empty()
	assert_str(line.label).is_equal("Biscuit")
	assert_str(String(line.speaker)).is_equal("dog")
	assert_array(line.fragments).is_not_empty()
	assert_str(line.key).starts_with("linepack.dog.")


func test_an_unknown_speaker_has_nothing_to_say() -> void:
	var variety := HllVariety.new(_registry)
	assert_object(variety.compose(&"ghost", Phase.Id.DAY, HllVarietyFixtures.state())).is_null()


func test_the_same_history_gives_the_same_line() -> void:
	var a := HllVariety.new(_registry)
	var b := HllVariety.new(_registry)
	for day in 20:
		var state := HllVarietyFixtures.state(day)
		for speaker in HllVariety.SPEAKERS:
			assert_str(a.compose(speaker, Phase.Id.DAY, state).text).is_equal(
				b.compose(speaker, Phase.Id.DAY, state).text
			)


func test_another_seed_gives_other_lines() -> void:
	var differing := 0
	for seed_value in 10:
		var a := HllVariety.new(_registry).compose(
			&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(0, seed_value)
		)
		var b := HllVariety.new(_registry).compose(
			&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(0, seed_value + 100)
		)
		if a.text != b.text:
			differing += 1
	assert_int(differing).is_greater(5)


func test_peeking_changes_nothing() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state(3)
	var before := JSON.stringify(variety.to_dict())
	var first := variety.compose(&"parents", Phase.Id.DAY, state, &"", false)
	var second := variety.compose(&"parents", Phase.Id.DAY, state, &"", false)
	assert_str(first.text).is_equal(second.text)
	assert_str(JSON.stringify(variety.to_dict())).is_equal(before)


func test_a_committed_line_is_not_said_again() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state(2)
	var seen: Dictionary = {}
	for i in 60:
		var line := variety.compose(&"narrator", Phase.Id.DAY, state)
		assert_bool(line.fresh).is_true()
		(
			assert_bool(seen.has(line.text))
			. override_failure_message("repeated: %s" % line.text)
			. is_false()
		)
		seen[line.text] = true


func test_a_small_pool_is_used_up_before_anything_repeats() -> void:
	var variety := _small([HllVarietyFixtures.plain_speaker(&"narrator", 3, 2)])
	var state := HllVarietyFixtures.state()
	var possible := 3 * 3 * 3
	var seen: Dictionary = {}
	for i in possible:
		var line := variety.compose(&"narrator", Phase.Id.DAY, state)
		assert_bool(line.fresh).is_true()
		assert_bool(seen.has(line.text)).is_false()
		seen[line.text] = true
	var again := variety.compose(&"narrator", Phase.Id.DAY, state)
	assert_bool(again.fresh).is_false()
	assert_bool(seen.has(again.text)).is_true()
	assert_int(seen.size()).is_equal(possible)


func test_an_exhausted_pool_repeats_a_line_that_was_said() -> void:
	var variety := _small([HllVarietyFixtures.plain_speaker(&"narrator", 1, 1)])
	var texts: Array[String] = []
	for i in 4:
		texts.append(
			variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(i * 40)).text
		)
	var after := variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(200))
	assert_bool(after.fresh).is_false()
	assert_bool(texts.has(after.text)).is_true()


# --- slots ------------------------------------------------------------------------


func test_party_names_fill_the_name_slot() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Hello {name}.")]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var state := HllVarietyFixtures.state()
	state.set_q(&"baby_names", ["Ziggy", "Moxie"])
	for day in 6:
		state.day_index = day
		var line := variety.compose(&"narrator", Phase.Id.DAY, state)
		assert_bool(line.text == "Hello Ziggy." or line.text == "Hello Moxie.").is_true()


func test_hostile_names_are_ignored() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Hello {name}.")]
	var packs: Array[HllLinePack] = [
		HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(3)
	]
	var variety := _small(packs)
	var state := HllVarietyFixtures.state()
	state.set_q(
		&"baby_names", ["{evil}", "", "x".repeat(40), "[b]bold[/b]", 5, "ok\nnewline", "Fine"]
	)
	var line := variety.compose(&"narrator", Phase.Id.DAY, state)
	assert_str(line.text).is_equal("Hello Fine.")
	state.qualities[&"baby_names"] = "not a list"
	line = variety.compose(&"narrator", Phase.Id.SUNSET, state)
	assert_str(line.text).starts_with("Hello name")


func test_numbers_come_from_the_campaign() -> void:
	var made: Array[Dictionary] = [
		_frag("c", "core", "Day {day}, {suspicion} suspicion, {cookies_eaten} cookies.")
	]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var state := HllVarietyFixtures.state(4)
	state.set_q(&"suspicion", 42.0)
	state.set_q(&"cookies_eaten", 3)
	assert_str(variety.compose(&"narrator", Phase.Id.DAY, state).text).is_equal(
		"Day 5, 42 suspicion, 3 cookies."
	)
	(
		assert_str(variety.compose(&"narrator", Phase.Id.NIGHT, HllVarietyFixtures.state()).text)
		. is_equal("Day 1, 0 suspicion, 0 cookies.")
	)


func test_a_word_that_matches_the_campaign_is_preferred() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "I hold {item}.")]
	var extra: Array[Dictionary] = [
		_frag("lamp", "slot", "the lamp", {"slot": "item", "key": "has_lamp"})
	]
	var packs: Array[HllLinePack] = [
		HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(3, extra)
	]
	var with_lamp := 0
	var variety := _small(packs)
	var state := HllVarietyFixtures.state()
	for day in 40:
		state.day_index = day
		if variety.compose(&"narrator", Phase.Id.DAY, state).text.contains("the lamp"):
			(
				assert_bool(false)
				. override_failure_message("the lamp was used without the flag")
				. is_true()
			)
	state.set_q(&"has_lamp", true)
	var other := _small(packs)
	for day in 40:
		state.day_index = day
		if other.compose(&"narrator", Phase.Id.DAY, state).text.contains("the lamp"):
			with_lamp += 1
	assert_int(with_lamp).is_greater(10)


func test_the_other_name_differs_from_the_name() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "{name} and {other}.")]
	var packs: Array[HllLinePack] = [
		HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(6)
	]
	var variety := _small(packs)
	var state := HllVarietyFixtures.state()
	for day in 30:
		state.day_index = day
		var parts := variety.compose(&"narrator", Phase.Id.DAY, state).text.trim_suffix(".").split(
			" and "
		)
		assert_str(parts[0]).is_not_equal(parts[1])


func test_sentences_start_with_a_capital_letter() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "{item}! {item}? done.")]
	var packs: Array[HllLinePack] = [
		HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(3)
	]
	var text := _small(packs).compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state()).text
	var regex := RegEx.create_from_string("^Item(\\d)! Item(\\d)\\? Done\\.$")
	var found := regex.search(text)
	assert_object(found).is_not_null()
	assert_str(found.get_string(1)).is_equal(found.get_string(2))


# --- callbacks and topics ---------------------------------------------------------


func test_an_event_line_waits_for_the_event() -> void:
	var made: Array[Dictionary] = [
		_frag("plain", "core", "Plain."),
		_frag("event", "core", "The vase remembers.", {"event": "day_vase_wobble"})
	]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var state := HllVarietyFixtures.state()
	var line := variety.compose(&"narrator", Phase.Id.DAY, state, &"", false)
	assert_str(line.text).is_equal("Plain.")
	state.log_event(HllStorySelector.JOURNAL_STORYLET, &"day_vase_wobble")
	var told := 0
	for day in 12:
		state.day_index = day
		if variety.compose(&"narrator", Phase.Id.DAY, state).text.contains("remembers"):
			told += 1
	assert_int(told).is_greater(0)


func test_a_callback_word_names_a_real_past_event() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Quiet {callback}.")]
	var extra: Array[Dictionary] = [
		_frag("cb", "slot", "since the vase", {"slot": "callback", "event": "day_vase_wobble"})
	]
	var packs: Array[HllLinePack] = [
		HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(3, extra)
	]
	var state := HllVarietyFixtures.state()
	var variety := _small(packs)
	for day in 20:
		state.day_index = day
		(
			assert_bool(
				variety.compose(&"narrator", Phase.Id.DAY, state).text.contains("since the vase")
			)
			. is_false()
		)
	state.log_event(HllStorySelector.JOURNAL_STORYLET, &"day_vase_wobble")
	var other := _small(packs)
	var named := 0
	for day in 20:
		state.day_index = day
		if other.compose(&"narrator", Phase.Id.DAY, state).text.contains("since the vase"):
			named += 1
	assert_int(named).is_greater(0)


func test_a_topic_picks_the_lines_about_it() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	var line := variety.compose(&"narrator", Phase.Id.MORNING, state, &"vase_broken")
	var ids: Array[String] = []
	for index in range(1, 6):
		ids.append("narrator.nar_core_%02d" % index)
	var used := false
	for fragment in line.fragments:
		if ids.has(fragment):
			used = true
	assert_bool(used).is_true()


func test_a_topic_falls_back_to_general_lines_when_it_runs_out() -> void:
	var made: Array[Dictionary] = [
		_frag("t", "core", "About cats.", {"topic": "cats"}),
		_frag("g1", "core", "General one."),
		_frag("g2", "core", "General two.")
	]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var state := HllVarietyFixtures.state()
	var first := variety.compose(&"narrator", Phase.Id.DAY, state, &"cats")
	assert_str(first.text).is_equal("About cats.")
	var second := variety.compose(&"narrator", Phase.Id.DAY, state, &"cats")
	assert_bool(second.fresh).is_true()
	assert_str(second.text).starts_with("General")
	var third := variety.compose(&"narrator", Phase.Id.DAY, state, &"cats")
	assert_bool(third.fresh).is_true()
	assert_str(third.text).is_not_equal(second.text)


func test_an_unknown_topic_still_speaks() -> void:
	var variety := HllVariety.new(_registry)
	var line := variety.compose(
		&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(), &"no_such_topic"
	)
	assert_str(line.text).is_not_empty()
