extends GdUnitTestSuite
## Localization, the saved section and who speaks.

var _registry: HllRegistry


func before() -> void:
	_registry = HllContent.load_all()


func _small(packs: Array[HllLinePack]) -> HllVariety:
	return HllVariety.new(HllVarietyFixtures.registry(packs), HllLocale.new())


func _frag(
	id: String, role: String, text: String, extra: Dictionary = {}, tone: String = "dry"
) -> Dictionary:
	return HllVarietyFixtures.fragment(id, role, text, extra, tone)


# --- localization -----------------------------------------------------------------


func test_a_translated_fragment_replaces_the_authored_text() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Hello.")]
	var pack := HllVarietyFixtures.pack(&"narrator", made)
	var locale := HllLocale.new()
	var problem := (
		locale
		. set_strings(
			&"de",
			{
				"linepack.narrator.c": "Hallo.",
				"linepack.narrator.label": "Erzaehler",
			}
		)
	)
	assert_str(problem).is_empty()
	var variety := HllVariety.new(HllVarietyFixtures.registry([pack]), locale)
	var line := variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state())
	assert_str(line.text).is_equal("Hallo.")
	assert_str(line.label).is_equal("Erzaehler")


func test_a_missing_translation_falls_back_to_the_authored_text() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Hello.")]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var line := variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state())
	assert_str(line.text).is_equal("Hello.")
	assert_str(line.label).is_equal("Narrator")


func test_a_translation_with_an_unknown_placeholder_never_leaves_it_in_the_line() -> void:
	var made: Array[Dictionary] = [_frag("c", "core", "Hello.")]
	var locale := HllLocale.new()
	locale.set_strings(&"de", {"linepack.narrator.c": "Hallo {zzz} und {name}."})
	var variety := HllVariety.new(
		HllVarietyFixtures.registry(
			[HllVarietyFixtures.pack(&"narrator", made), HllVarietyFixtures.lexicon(3)]
		),
		locale
	)
	var line := variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state())
	assert_bool((line.text).contains("{")).is_false()
	assert_str(line.text).contains("that")


# --- saving -----------------------------------------------------------------------


func test_the_section_survives_a_save_and_the_next_line_is_new() -> void:
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state(1)
	var told: Array[String] = []
	for i in 20:
		told.append(variety.compose(&"narrator", Phase.Id.DAY, state).text)
	var data: Variant = JSON.parse_string(JSON.stringify(variety.to_dict()))
	assert_str(HllVariety.problem(data)).is_empty()
	var restored := HllVariety.new(_registry)
	restored.load_dict(data)
	assert_str(JSON.stringify(restored.to_dict())).is_equal(JSON.stringify(variety.to_dict()))
	var next := restored.compose(&"narrator", Phase.Id.DAY, state)
	assert_bool(told.has(next.text)).is_false()
	assert_bool(next.fresh).is_true()


func test_the_default_section_is_valid() -> void:
	var section := HllVariety.default_section()
	assert_str(HllVariety.problem(section)).is_empty()
	var variety := HllVariety.new(_registry)
	variety.load_dict(section)
	assert_str(JSON.stringify(variety.to_dict())).is_equal(JSON.stringify(section))


func test_a_damaged_section_loads_what_is_valid() -> void:
	var variety := HllVariety.new(_registry)
	(
		variety
		. load_dict(
			{
				"version": 1,
				"novelty": {"version": 1, "day": 3, "seen": {"line": {"narrator.1": [2, 1]}}},
				"gags":
				{
					"good": [2, 5],
					"Bad Name": [1, 1],
					"short": [1],
					"huge": [99, 1],
					"nan": ["x", 1]
				},
			}
		)
	)
	assert_int(variety.novelty.seen_count(&"line", "narrator.1")).is_equal(2)
	assert_int(variety.gag_stage("good")).is_equal(2)
	assert_int(variety.gag_stage("huge")).is_equal(0)
	variety.load_dict("garbage")
	assert_int(variety.novelty.size(&"line")).is_equal(0)


func test_fuzzed_sections_never_break_the_loader() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(8102))
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	for i in 12:
		variety.compose(&"babies", Phase.Id.DAY, state)
	var base := variety.to_dict()
	for i in HllFuzz.env_iterations(200):
		var data: Variant = (
			HllFuzz.random_variant(rng)
			if rng.chance(0.3)
			else HllFuzz.mutate_variant(rng, base, 0.3)
		)
		var loaded := HllVariety.new(_registry)
		loaded.load_dict(data)
		assert_str(HllVariety.problem(loaded.to_dict())).is_empty()
		assert_object(loaded.compose(&"babies", Phase.Id.DAY, state)).is_not_null()


# --- who speaks -------------------------------------------------------------------


func test_portraits_map_to_speaker_packs() -> void:
	assert_str(String(HllVariety.speaker_for_portrait(&"parent"))).is_equal("parents")
	assert_str(String(HllVariety.speaker_for_portrait(&"dog"))).is_equal("dog")
	assert_str(String(HllVariety.speaker_for_portrait(&"baby_scared"))).is_equal("babies")
	assert_str(String(HllVariety.speaker_for_portrait(&"narrator"))).is_equal("narrator")
	assert_str(String(HllVariety.speaker_for_portrait(&"nothing"))).is_equal("narrator")


func test_the_narrator_hands_over_to_neighbours_by_day_and_bosses_by_night() -> void:
	var variety := HllVariety.new(_registry)
	var day_speakers: Dictionary = {}
	var night_speakers: Dictionary = {}
	for day in 40:
		var state := HllVarietyFixtures.state(day)
		day_speakers[variety.ambient_speaker(Phase.Id.DAY, state, &"narrator")] = true
		night_speakers[variety.ambient_speaker(Phase.Id.NIGHT, state, &"narrator")] = true
		assert_str(String(variety.ambient_speaker(Phase.Id.DAY, state, &"dog"))).is_equal("dog")
	assert_bool(day_speakers.has(&"neighbours") and day_speakers.has(&"narrator")).is_true()
	assert_bool(night_speakers.has(&"bosses") and night_speakers.has(&"narrator")).is_true()
	assert_bool(day_speakers.has(&"bosses")).is_false()
