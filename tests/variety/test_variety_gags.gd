extends GdUnitTestSuite
## Moods and running gags.

var _registry: HllRegistry


func before() -> void:
	_registry = HllContent.load_all()


func _small(packs: Array[HllLinePack]) -> HllVariety:
	return HllVariety.new(HllVarietyFixtures.registry(packs), HllLocale.new())


func _frag(
	id: String, role: String, text: String, extra: Dictionary = {}, tone: String = "dry"
) -> Dictionary:
	return HllVarietyFixtures.fragment(id, role, text, extra, tone)


# --- moods ------------------------------------------------------------------------


func test_the_mood_follows_what_the_party_did() -> void:
	var state := HllVarietyFixtures.state()
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("dry")
	assert_str(HllVariety.mood_for(state, Phase.Id.NIGHT)).is_equal("sleepy")
	state.set_q(&"cookies_eaten", 2)
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("giddy")
	state.set_q(&"body_gassy", true)
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("gross")
	state.set_q(&"night_won", true)
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("smug")
	state.set_q(&"suspicion", 70)
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("worried")
	state.set_q(&"night_lost", true)
	assert_str(HllVariety.mood_for(state, Phase.Id.DAY)).is_equal("dramatic")


func test_a_mood_leans_the_tone_of_the_lines() -> void:
	var tones: Dictionary = {}
	var variety := HllVariety.new(_registry)
	var state := HllVarietyFixtures.state()
	state.set_q(&"night_lost", true)
	for day in 60:
		state.day_index = day
		var line := variety.compose(&"parents", Phase.Id.DAY, state)
		assert_str(line.mood).is_equal("dramatic")
		tones[line.tone] = int(tones.get(line.tone, 0)) + 1
	var calm := HllVariety.new(_registry)
	var calm_state := HllVarietyFixtures.state()
	var calm_tones: Dictionary = {}
	for day in 60:
		calm_state.day_index = day
		var line := calm.compose(&"parents", Phase.Id.DAY, calm_state)
		calm_tones[line.tone] = int(calm_tones.get(line.tone, 0)) + 1
	assert_int(int(tones.get("dramatic", 0))).is_greater(int(calm_tones.get("dramatic", 0)))


# --- running gags -----------------------------------------------------------------


func test_a_gag_moves_on_one_step_each_time_and_then_retires() -> void:
	var made: Array[Dictionary] = [
		_frag("filler", "core", "Filler."),
		_frag("g0", "core", "Gag step zero.", {"gag": "sock", "stage": 0}),
		_frag("g1", "core", "Gag step one.", {"gag": "sock", "stage": 1}),
		_frag("g2", "core", "Gag step two.", {"gag": "sock", "stage": 2}),
	]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var told: Array[String] = []
	for day in 80:
		var line := variety.compose(&"narrator", Phase.Id.DAY, HllVarietyFixtures.state(day))
		if line.text.begins_with("Gag"):
			told.append(line.text)
	assert_array(told).is_equal(["Gag step zero.", "Gag step one.", "Gag step two."])
	assert_int(variety.gag_stage("sock")).is_equal(3)


func test_a_gag_is_not_told_twice_in_one_day() -> void:
	var made: Array[Dictionary] = [
		_frag("filler", "core", "Filler one."),
		_frag("filler2", "core", "Filler two."),
		_frag("g0", "core", "Gag step zero.", {"gag": "sock", "stage": 0}),
		_frag("g1", "core", "Gag step one.", {"gag": "sock", "stage": 1}),
	]
	var variety := _small([HllVarietyFixtures.pack(&"narrator", made)])
	var state := HllVarietyFixtures.state(5)
	for i in 30:
		variety.compose(&"narrator", Phase.Id.DAY, state)
		assert_int(variety.gag_stage("sock")).is_less_equal(1)
