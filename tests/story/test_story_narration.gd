# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Narration cues: where lines come from, callbacks to real choices, localization,
## volume, mute and subtitle settings, and that each line is told once.

const ANA := &"ana"

var _registry: HllRegistry
var _state: CampaignState
var _engine: HllStoryEngine
var _pipeline: HllNarrationPipeline


func before_test() -> void:
	_registry = HllContent.load_all()
	_state = CampaignState.new()
	_state.rng_seed = 3
	_state.day_index = 1
	_engine = HllStoryEngine.new(_registry, _state)
	_pipeline = HllNarrationPipeline.new(_registry)


func _day_choice(index: int) -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_engine.choose(index, [ANA])


func _texts(cues: Array[HllNarrationPipeline.Cue]) -> Array[String]:
	var out: Array[String] = []
	for cue in cues:
		out.append(cue.text)
	return out


func _ids(cues: Array[HllNarrationPipeline.Cue]) -> Array[String]:
	var out: Array[String] = []
	for cue in cues:
		out.append(String(cue.line_id))
	return out


func _spanish() -> HllLocale:
	var locale := HllLocale.new()
	var problem := (
		locale
		. set_strings(
			&"es",
			{
				"narration.ep1_n_trail.text": 'Esta manana el plan era: "{choice}" Audaz. Peludo.',
				"storylet.ep1_day_sock_trail.choice_0_label": "Sigue el rastro de pelusa.",
			}
		)
	)
	assert_str(problem).is_empty()
	return locale


# --- where narration speaks -----------------------------------------------------------------


func test_nothing_is_narrated_before_anything_has_happened() -> void:
	for phase: Phase.Id in Phase.ORDER:
		assert_array(_pipeline.plan(phase, _state, _engine.journal)).is_empty()


func test_a_callback_quotes_the_option_the_party_really_took() -> void:
	_day_choice(0)
	var cues := _pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal)
	assert_array(_ids(cues)).contains_exactly(["ep1_n_trail"])
	assert_str(cues[0].text).contains('"Follow the fluff trail."')


func test_a_different_choice_gets_a_different_callback() -> void:
	_day_choice(2)
	var cues := _pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal)
	assert_array(_ids(cues)).contains_exactly(["ep1_n_nap"])
	assert_str(cues[0].text).contains('"Ignore it and nap."')
	assert_str(cues[0].text).not_contains("fluff")


func test_the_fallback_story_has_its_own_callback() -> void:
	_state.set_q(&"away_dog", true)
	_day_choice(0)
	assert_array(_ids(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal))).contains_exactly(
		["ep1_n_trail_alone"]
	)


func test_a_line_waits_for_its_own_phase() -> void:
	_day_choice(0)
	assert_array(_pipeline.plan(Phase.Id.DAY, _state, _engine.journal)).is_empty()
	assert_array(_pipeline.plan(Phase.Id.NIGHT, _state, _engine.journal)).is_empty()


func test_a_discovery_triggers_its_line() -> void:
	assert_array(_pipeline.plan(Phase.Id.NIGHT, _state, _engine.journal)).is_empty()
	_engine.journal.discover(&"ep1_clue_laundry", HllClue.Scope.SHARED, ANA, 1)
	assert_array(_ids(_pipeline.plan(Phase.Id.NIGHT, _state, _engine.journal))).contains_exactly(
		["ep1_n_laundry"]
	)


func test_a_consequence_line_needs_both_the_outcome_and_the_earlier_choice() -> void:
	_state.set_q(&"ep1_aftermath", &"proud")
	assert_array(_pipeline.plan(Phase.Id.DAY, _state, _engine.journal)).is_empty()
	_state.log_event(HllStorySelector.JOURNAL_CHOICE, &"ep1_sunset_laundry_chat", {"index": 1})
	assert_array(_pipeline.plan(Phase.Id.DAY, _state, _engine.journal)).is_empty()
	_state.log_event(HllStorySelector.JOURNAL_CHOICE, &"ep1_sunset_laundry_chat", {"index": 0})
	var cues := _pipeline.plan(Phase.Id.DAY, _state, _engine.journal)
	assert_array(_ids(cues)).contains_exactly(["ep1_n_after_proud"])
	assert_str(cues[0].text).contains("Listen closely to the count.")


func test_the_latest_choice_at_a_repeated_storylet_is_the_one_quoted() -> void:
	_state.log_event(HllStorySelector.JOURNAL_CHOICE, &"ep1_day_sock_trail", {"index": 0})
	_state.log_event(HllStorySelector.JOURNAL_CHOICE, &"ep1_day_sock_trail", {"index": 2})
	assert_array(_ids(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal))).contains_exactly(
		["ep1_n_nap"]
	)


func test_quality_placeholders_read_the_campaign() -> void:
	var line := HllStoryFixtures.line(&"counts", Phase.Id.DAY, "Suspicion is {suspicion}.")
	var pipeline := HllNarrationPipeline.new(HllStoryFixtures.registry([], [], [], [line]))
	_state.set_q(&"suspicion", 42.0)
	assert_str(pipeline.plan(Phase.Id.DAY, _state, _engine.journal)[0].text).is_equal(
		"Suspicion is 42."
	)


# --- told once, and rarely ---------------------------------------------------------------------


func test_playing_marks_lines_as_told_and_they_do_not_repeat() -> void:
	_day_choice(0)
	assert_int(_pipeline.play(Phase.Id.SUNSET, _state, _engine.journal).size()).is_equal(1)
	assert_bool(_engine.journal.was_narrated(&"ep1_n_trail")).is_true()
	assert_array(_pipeline.play(Phase.Id.SUNSET, _state, _engine.journal)).is_empty()


func test_planning_changes_nothing() -> void:
	_day_choice(0)
	var before := _engine.journal.to_dict()
	var first := _ids(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal))
	assert_array(_ids(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal))).is_equal(first)
	assert_dict(_engine.journal.to_dict()).is_equal(before)


func test_told_lines_stay_told_after_a_save() -> void:
	_day_choice(0)
	_pipeline.play(Phase.Id.SUNSET, _state, _engine.journal)
	var restored := HllStoryJournal.from_dict(_engine.journal.to_dict())
	assert_array(_pipeline.plan(Phase.Id.SUNSET, _state, restored)).is_empty()


func test_a_phase_gets_at_most_two_cues_best_first() -> void:
	var lines: Array = []
	for i in 5:
		var line := HllStoryFixtures.line(StringName("l_%d" % i), Phase.Id.DAY, "Line %d." % i)
		line.priority = i % 3
		lines.append(line)
	var pipeline := HllNarrationPipeline.new(HllStoryFixtures.registry([], [], [], lines))
	var cues := pipeline.plan(Phase.Id.DAY, _state, _engine.journal)
	assert_array(_ids(cues)).contains_exactly(["l_2", "l_1"])
	pipeline.play(Phase.Id.DAY, _state, _engine.journal)
	assert_array(_ids(pipeline.plan(Phase.Id.DAY, _state, _engine.journal))).contains_exactly(
		["l_4", "l_0"]
	)


# --- localization ------------------------------------------------------------------------------


func test_a_translation_replaces_the_text_and_the_quoted_option() -> void:
	_day_choice(0)
	_pipeline.locale = _spanish()
	var cue := _pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal)[0]
	assert_str(cue.text).is_equal(
		'Esta manana el plan era: "Sigue el rastro de pelusa." Audaz. Peludo.'
	)
	assert_str(cue.key).is_equal("narration.ep1_n_trail.text")


func test_a_missing_option_translation_falls_back_to_the_authored_label() -> void:
	_day_choice(1)
	var locale := HllLocale.new()
	locale.set_strings(&"es", {"narration.ep1_n_dog.text": 'Hoy: "{choice}"'})
	_pipeline.locale = locale
	assert_str(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal)[0].text).is_equal(
		'Hoy: "Let Biscuit sniff it out."'
	)


func test_a_catalogue_without_the_key_never_silences_a_line() -> void:
	_day_choice(0)
	var locale := HllLocale.new()
	locale.set_strings(&"fr", {"move.binky_blast.name": "Souffle"})
	_pipeline.locale = locale
	assert_str(_pipeline.plan(Phase.Id.SUNSET, _state, _engine.journal)[0].text).contains(
		"Follow the fluff trail."
	)


func test_the_shipped_catalogue_holds_every_narration_key() -> void:
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	assert_bool(loaded.ok()).is_true()
	for id in _registry.ids(HllContent.KIND_NARRATION):
		var key := HllRegistry.loc_key(HllContent.KIND_NARRATION, id, "text")
		assert_bool(loaded.locale.has(key)).override_failure_message("missing " + key).is_true()


# --- volume, mute and subtitles -------------------------------------------------------------------


func _voiced() -> HllNarrationPipeline:
	var voiced := HllStoryFixtures.line(&"voiced", Phase.Id.DAY, "A voiced line.")
	voiced.voice_id = &"narrator_voiced"
	var silent := HllStoryFixtures.line(&"silent", Phase.Id.DAY, "A line with no recording.")
	return HllNarrationPipeline.new(HllStoryFixtures.registry([], [], [], [voiced, silent]))


func _cue(cues: Array[HllNarrationPipeline.Cue], id: StringName) -> HllNarrationPipeline.Cue:
	for cue in cues:
		if cue.line_id == id:
			return cue
	return null


func test_the_voice_plays_at_the_chosen_volume_and_a_line_with_no_voice_has_none() -> void:
	var pipeline := _voiced()
	pipeline.set_volume(0.5)
	var cues := pipeline.plan(Phase.Id.DAY, _state, _engine.journal)
	assert_float(_cue(cues, &"voiced").voice_gain).is_equal(0.5)
	assert_float(_cue(cues, &"silent").voice_gain).is_equal(0.0)
	assert_str(String(_cue(cues, &"voiced").voice_id)).is_equal("narrator_voiced")


func test_mute_silences_the_voice_but_keeps_the_subtitle() -> void:
	var pipeline := _voiced()
	pipeline.set_muted(true)
	var cue := _cue(pipeline.plan(Phase.Id.DAY, _state, _engine.journal), &"voiced")
	assert_float(cue.voice_gain).is_equal(0.0)
	assert_bool(cue.show_subtitle).is_true()
	assert_str(cue.text).is_equal("A voiced line.")
	pipeline.set_muted(false)
	(
		assert_float(
			_cue(pipeline.plan(Phase.Id.DAY, _state, _engine.journal), &"voiced").voice_gain
		)
		. is_equal(HllNarrationPipeline.DEFAULT_VOLUME)
	)


func test_subtitles_can_be_turned_off_and_on() -> void:
	var pipeline := _voiced()
	pipeline.set_subtitles(false)
	(
		assert_bool(
			_cue(pipeline.plan(Phase.Id.DAY, _state, _engine.journal), &"voiced").show_subtitle
		)
		. is_false()
	)
	pipeline.set_subtitles(true)
	(
		assert_bool(
			_cue(pipeline.plan(Phase.Id.DAY, _state, _engine.journal), &"voiced").show_subtitle
		)
		. is_true()
	)


func test_volume_is_clamped_and_nonsense_is_ignored() -> void:
	var pipeline := HllNarrationPipeline.new(_registry)
	pipeline.set_volume(-3.0)
	assert_float(pipeline.volume).is_equal(0.0)
	pipeline.set_volume(7.0)
	assert_float(pipeline.volume).is_equal(1.0)
	pipeline.set_volume(0.25)
	pipeline.set_volume(NAN)
	pipeline.set_volume(INF)
	assert_float(pipeline.volume).is_equal(0.25)


func test_a_setting_that_does_not_change_raises_no_signal() -> void:
	var seen: Array[int] = []
	_pipeline.settings_changed.connect(func() -> void: seen.append(1))
	_pipeline.set_volume(HllNarrationPipeline.DEFAULT_VOLUME)
	_pipeline.set_muted(false)
	_pipeline.set_subtitles(true)
	assert_array(seen).is_empty()
	_pipeline.set_volume(0.1)
	_pipeline.set_muted(true)
	_pipeline.set_subtitles(false)
	assert_int(seen.size()).is_equal(3)


func test_settings_round_trip_and_bad_settings_keep_the_current_value() -> void:
	_pipeline.set_volume(0.3)
	_pipeline.set_muted(true)
	_pipeline.set_subtitles(false)
	var other := HllNarrationPipeline.new(_registry)
	other.apply_settings(_pipeline.settings_to_dict())
	assert_dict(other.settings_to_dict()).is_equal(_pipeline.settings_to_dict())
	other.apply_settings({"volume": "loud", "muted": 1, "subtitles": null})
	assert_dict(other.settings_to_dict()).is_equal(_pipeline.settings_to_dict())
	other.apply_settings("not a dictionary")
	other.apply_settings({"volume": 9})
	assert_float(other.volume).is_equal(1.0)


func test_a_cue_is_shown_long_enough_to_read_but_not_forever() -> void:
	var short := HllStoryFixtures.line(&"short", Phase.Id.DAY, "Hi.")
	var long := HllStoryFixtures.line(&"long", Phase.Id.DAY, "word ".repeat(400))
	var pipeline := HllNarrationPipeline.new(HllStoryFixtures.registry([], [], [], [short, long]))
	var cues := pipeline.plan(Phase.Id.DAY, _state, _engine.journal)
	assert_float(_cue(cues, &"short").seconds).is_equal(HllNarrationPipeline.MIN_SECONDS)
	assert_float(_cue(cues, &"long").seconds).is_equal(HllNarrationPipeline.MAX_SECONDS)


func test_play_reaches_the_signal_and_the_sink_hook() -> void:
	_day_choice(0)
	var heard: Array[String] = []
	var hooked: Array[String] = []
	_pipeline.cue_ready.connect(
		func(cue: HllNarrationPipeline.Cue) -> void: heard.append(String(cue.line_id))
	)
	_pipeline.sink = func(cue: HllNarrationPipeline.Cue) -> void: hooked.append(cue.text)
	_pipeline.play(Phase.Id.SUNSET, _state, _engine.journal)
	assert_array(heard).contains_exactly(["ep1_n_trail"])
	assert_int(hooked.size()).is_equal(1)


func test_every_shipped_line_is_silent_until_voice_assets_exist() -> void:
	# No recorded voice ships yet: every line is subtitle-only.
	for id in _registry.ids(HllContent.KIND_NARRATION):
		var line := _registry.get_resource(HllContent.KIND_NARRATION, id) as HllNarrationLine
		assert_str(String(line.voice_id)).is_empty()
