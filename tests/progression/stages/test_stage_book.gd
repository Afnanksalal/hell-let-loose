extends GdUnitTestSuite
## The `stages` campaign section: round trip, schema, history by verb, seasons, the told-lines
## list and hostile input. The section is tested alone, as the brief requires.

const SEED: int = 150159

var catalogue: HllStageCatalogue
var config: HllElderConfig
var book: HllStageBook
var legacy: HllLegacy


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	config = HllStageSamples.elders()
	book = HllStageBook.new()
	legacy = HllStageSamples.legacy_at(&"ana", 0, 0)


func _populated() -> HllStageBook:
	var out := HllStageBook.new()
	out.enter_stage(&"ana", 0, HllStageSamples.signals(1.0, 2.0, 0.0, 1.5))
	out.note_verb(catalogue, legacy, &"ana", &"crawl")
	out.note_verb(catalogue, legacy, &"ana", &"babble")
	var elder := HllElder.new()
	elder.id = &"bea"
	elder.role = HllElderConfig.ROLE_PARENT
	elder.traits = {&"warmth": 40, &"order": 30, &"wit": 10, &"courage": 10, &"mischief": 10}
	elder.known_for = [&"cook_dinner"]
	elder.remembered = ["friend_biscuit"]
	out.elders[&"bea"] = elder
	out.mark_seen("stage_line:baby:3", 4)
	out.last_season = 2
	return out


func test_an_empty_section_is_valid_and_loads() -> void:
	var raw := HllStageBook.empty_dict()
	assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(raw))).is_empty()
	var loaded := HllStageBook.from_dict(raw)
	assert_dict(loaded.elders).is_empty()
	assert_int(loaded.last_season).is_equal(0)


func test_a_populated_section_survives_a_save_round_trip() -> void:
	var original := _populated()
	var json := JSON.stringify(HllSaveCodec.plain_data(original.to_dict()))
	var parsed := JSON.parse_string(json) as Dictionary
	assert_str(HllStageBook.problem_with(parsed)).is_empty()
	var loaded := HllStageBook.from_dict(HllSaveCodec.revive(parsed) as Dictionary)
	assert_dict(_normal(loaded.to_dict())).is_equal(_normal(original.to_dict()))
	assert_int(loaded.elder(&"bea").seasons).is_equal(0)
	assert_bool(loaded.has_seen("stage_line:baby:3")).is_true()


func test_verbs_are_counted_by_verb_and_trait() -> void:
	assert_int(book.note_verb(catalogue, legacy, &"ana", &"crawl")).is_equal(HllStageBook.Note.OK)
	book.note_verb(catalogue, legacy, &"ana", &"crawl")
	book.note_verb(catalogue, legacy, &"ana", &"snuggle")
	var entry: Dictionary = book.history[&"ana"]
	assert_int(entry["verbs"]["crawl"]).is_equal(2)
	assert_int(entry["traits"]["courage"]).is_equal(2)
	assert_int(entry["traits"]["warmth"]).is_equal(1)


func test_a_verb_of_another_stage_or_an_unknown_actor_changes_nothing() -> void:
	var before := book.to_dict()
	assert_int(book.note_verb(catalogue, legacy, &"ana", &"sigh")).is_equal(
		HllStageBook.Note.UNKNOWN_VERB
	)
	assert_int(book.note_verb(catalogue, legacy, &"zed", &"crawl")).is_equal(
		HllStageBook.Note.UNKNOWN_ACTOR
	)
	assert_int(book.note_verb(catalogue, legacy, &"ana", &"")).is_equal(
		HllStageBook.Note.UNKNOWN_VERB
	)
	assert_dict(book.to_dict()).is_equal(before)


func test_a_verb_is_judged_by_the_stage_the_character_is_in() -> void:
	legacy.stages[&"ana"] = {"stage": 3, "since_day": 0}
	assert_int(book.note_verb(catalogue, legacy, &"ana", &"sigh")).is_equal(HllStageBook.Note.OK)
	assert_int(book.note_verb(catalogue, legacy, &"ana", &"crawl")).is_equal(
		HllStageBook.Note.UNKNOWN_VERB
	)


func test_the_history_of_too_many_characters_is_refused() -> void:
	for i in HllStageBook.MAX_ACTORS:
		var actor := StringName("kid_%d" % i)
		legacy.stages[actor] = {"stage": 0, "since_day": 0}
		assert_int(book.note_verb(catalogue, legacy, actor, &"crawl")).is_equal(
			HllStageBook.Note.OK
		)
	legacy.stages[&"one_more"] = {"stage": 0, "since_day": 0}
	assert_int(book.note_verb(catalogue, legacy, &"one_more", &"crawl")).is_equal(
		HllStageBook.Note.FULL
	)
	assert_dict(book.history).has_size(HllStageBook.MAX_ACTORS)


func test_seasons_follow_the_campaign_day_count() -> void:
	var span := config.season_days
	assert_int(HllStageBook.season_of(0, config)).is_equal(0)
	assert_int(HllStageBook.season_of(span - 1, config)).is_equal(0)
	assert_int(HllStageBook.season_of(span, config)).is_equal(1)
	assert_int(HllStageBook.season_of(span * 5 + 3, config)).is_equal(5)
	assert_int(HllStageBook.season_of(-4, config)).is_equal(0)


func test_a_season_passes_once_however_often_the_day_ends() -> void:
	book = _populated()
	book.last_season = 0
	var state := CampaignState.new()
	state.day_index = config.season_days
	for i in 5:
		book.end_day(state, config)
	assert_int(book.elder(&"bea").seasons).is_equal(1)
	state.day_index = config.season_days * 4 + 1
	book.end_day(state, config)
	assert_int(book.elder(&"bea").seasons).is_equal(4)
	state.day_index = 3
	book.end_day(state, config)
	assert_int(book.elder(&"bea").seasons).is_equal(4)
	assert_int(book.last_season).is_equal(4)


func test_a_longer_season_slows_the_fade() -> void:
	var slow := HllElderConfig.from_dict(_raw_elders())
	var raw := _raw_elders()
	raw["season_days"] = config.season_days * 3
	var slower := HllElderConfig.from_dict(raw)
	var a := _populated()
	a.last_season = 0
	var b := _populated()
	b.last_season = 0
	var state := CampaignState.new()
	state.day_index = config.season_days * 6
	a.end_day(state, slow)
	b.end_day(state, slower)
	assert_int(a.elder(&"bea").seasons).is_equal(6)
	assert_int(b.elder(&"bea").seasons).is_equal(2)


func test_the_baseline_is_kept_per_stage() -> void:
	var first := HllStageSamples.signals(1.0, 1.0, 1.0, 1.0)
	var later := HllStageSamples.signals(5.0, 5.0, 5.0, 5.0)
	assert_float(book.baseline_for(&"ana", 0, first).memories).is_equal(1.0)
	assert_float(book.baseline_for(&"ana", 0, later).memories).is_equal(1.0)
	assert_float(book.baseline_for(&"ana", 1, later).memories).is_equal(5.0)
	assert_float(book.baseline_for(&"ana", 1, first).memories).is_equal(5.0)


func test_the_told_list_is_capped_and_drops_the_oldest() -> void:
	for i in HllStageBook.MAX_SEEN + 20:
		book.mark_seen("line_%d" % i, i)
	assert_dict(book.seen).has_size(HllStageBook.MAX_SEEN)
	assert_bool(book.has_seen("line_0")).is_false()
	assert_bool(book.has_seen("line_%d" % (HllStageBook.MAX_SEEN + 19))).is_true()


func test_the_section_holds_nothing_that_carries_power() -> void:
	var keys: Array = HllStageBook.empty_dict().keys()
	keys.sort()
	assert_array(keys).is_equal(
		[
			"baselines",
			"earned",
			"elders",
			"history",
			"last_season",
			"observed",
			"repeats",
			"seen",
			"version"
		]
	)
	var elder_keys: Array = _populated().elder(&"bea").to_dict().keys()
	elder_keys.sort()
	assert_array(elder_keys).is_equal(
		["known_for", "origin_generation", "remembered", "role", "seasons", "traits"]
	)


func test_hostile_sections_are_refused_by_the_schema() -> void:
	var good := HllSaveCodec.plain_data(_populated().to_dict()) as Dictionary
	var cases: Dictionary = {}
	var wrong_role: Dictionary = good.duplicate(true)
	wrong_role["elders"]["bea"]["role"] = "king"
	cases["an unknown role"] = wrong_role
	var huge_trait: Dictionary = good.duplicate(true)
	huge_trait["elders"]["bea"]["traits"]["warmth"] = 9000
	cases["a trait over the limit"] = huge_trait
	var negative_season: Dictionary = good.duplicate(true)
	negative_season["elders"]["bea"]["seasons"] = -1
	cases["a negative season"] = negative_season
	var missing: Dictionary = good.duplicate(true)
	missing.erase("seen")
	cases["a missing field"] = missing
	var extra: Dictionary = good.duplicate(true)
	extra["bonus_power"] = 100
	cases["a field that does not exist"] = extra
	var bad_id: Dictionary = good.duplicate(true)
	bad_id["elders"]["bea"]["known_for"] = ["Not An Id!"]
	cases["a bad verb id"] = bad_id
	var floaty: Dictionary = good.duplicate(true)
	floaty["last_season"] = 1.5
	cases["a fractional season"] = floaty
	var text_signals: Dictionary = good.duplicate(true)
	text_signals["baselines"]["ana"]["signals"]["memories"] = "many"
	cases["text for a number"] = text_signals
	for label: String in cases:
		(
			assert_str(HllStageBook.problem_with(cases[label]))
			. override_failure_message(label)
			. is_not_empty()
		)


func test_random_damage_never_gets_past_the_schema_or_breaks_loading() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var good: Variant = HllSaveCodec.plain_data(_populated().to_dict())
	for i in HllFuzz.env_iterations(200):
		var damaged: Variant = HllFuzz.mutate_variant(rng, good)
		if not damaged is Dictionary:
			continue
		var problem := HllStageBook.problem_with(damaged as Dictionary)
		if problem.is_empty():
			var loaded := HllStageBook.from_dict(HllSaveCodec.revive(damaged) as Dictionary)
			(
				assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(loaded.to_dict())))
				. is_empty()
			)


func _normal(raw: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(HllSaveCodec.plain_data(raw))) as Dictionary


func _raw_elders() -> Dictionary:
	var text := FileAccess.get_file_as_string(HllElderConfig.PATH)
	return JSON.parse_string(text) as Dictionary
