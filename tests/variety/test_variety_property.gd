extends GdUnitTestSuite
## Seeded play over many days: no line is ever repeated, and no line ever shows an empty or
## unfilled slot, whatever the campaign looks like. A failure names the seed; replay it with
## HLL_FUZZ_SEED=<seed>.

const SEED := 8103
const DAYS := 100
const PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN]
const FLAGS: Array[StringName] = [
	&"vase_broken",
	&"dog_friend",
	&"has_flashlight",
	&"night_won",
	&"night_lost",
	&"bedtime_caught",
	&"body_gassy",
	&"body_milk_belly",
	&"body_sticky",
	&"body_hyper",
	&"body_sleepy",
	&"boss_sock_monster",
	&"boss_haunted_mobile",
]
const EVENTS: Array[StringName] = [
	&"day_vase_wobble",
	&"day_cookie_heist",
	&"day_dog_negotiation",
	&"day_dog_tea_party",
	&"day_flashlight_find",
	&"day_parent_interrogation",
	&"bed_crib_breakout",
	&"bed_lullaby",
	&"ep1_day_sock_trail",
	&"ep1_sunset_laundry_chat",
	&"night_dog_bark",
	&"morning_vase_inquiry",
	&"ep1_night_sock_monster",
	&"night_open_haunted_mobile",
	&"night_clue_scrawl",
	&"ep1_dawn_triumph",
]
const NAMES: Array[String] = ["Ziggy", "Moxie", "Juniper", "Biff"]

var _registry: HllRegistry
var _locale: HllLocale


func before() -> void:
	_registry = HllContent.load_all()
	_locale = HllContent.locale()


func _campaign(rng: HllTestRng, day: int, seed_value: int) -> CampaignState:
	var state := CampaignState.new()
	state.rng_seed = seed_value
	state.day_index = day
	state.set_q(&"suspicion", rng.int_in(0, 100))
	state.set_q(&"cookies_eaten", rng.int_in(0, 6))
	for flag in FLAGS:
		if rng.chance(0.3):
			state.set_q(flag, true)
	if rng.chance(0.5):
		var names: Array[String] = []
		for name in NAMES:
			if rng.chance(0.6):
				names.append(name)
		state.set_q(&"baby_names", names)
	for event in EVENTS:
		if rng.chance(0.25):
			state.log_event(HllStorySelector.JOURNAL_STORYLET, event)
	return state


func _line_problems(text: String) -> Array[String]:
	var out: Array[String] = []
	if text.strip_edges().is_empty():
		out.append("empty line")
	if text.contains("{") or text.contains("}"):
		out.append("unfilled slot in: %s" % text)
	if text.contains("  ") or text != text.strip_edges():
		out.append("stray space in: %s" % text)
	if text.contains(" ,") or text.contains(" .") or text.contains("()"):
		out.append("stray punctuation in: %s" % text)
	var first := text.substr(0, 1)
	if first != "*" and first != first.to_upper():
		out.append("does not start with a capital: %s" % text)
	return out


func test_one_hundred_days_repeat_no_line() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var variety := HllVariety.new(_registry, _locale)
	var said: Dictionary = {}
	var lines := 0
	for day in DAYS:
		var state := _campaign(rng, day, seed_value)
		for phase in PHASES:
			var texts: Array[String] = HllNarrator.callbacks(state, phase, variety)
			for speaker in HllVariety.SPEAKERS:
				if speaker == &"narrator" or rng.chance(0.5):
					var line := variety.compose(speaker, phase, state)
					assert_object(line).is_not_null()
					(
						assert_bool(line.fresh)
						. override_failure_message(
							"seed %d day %d: %s ran out of fresh lines" % [seed_value, day, speaker]
						)
						. is_true()
					)
					texts.append(line.text)
			for text in texts:
				(
					assert_bool(said.has(text))
					. override_failure_message(
						"seed %d day %d: repeated line: %s" % [seed_value, day, text]
					)
					. is_false()
				)
				said[text] = true
				lines += 1
	assert_int(lines).is_greater(DAYS * 8)
	assert_int(said.size()).is_equal(lines)


func test_one_hundred_days_leave_no_empty_slot() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED + 1)
	var rng := HllTestRng.new(seed_value)
	var variety := HllVariety.new(_registry, _locale)
	for day in DAYS:
		var state := _campaign(rng, day, seed_value)
		for phase in PHASES:
			for speaker in HllVariety.SPEAKERS:
				var line := variety.compose(speaker, phase, state)
				var problems := _line_problems(line.text)
				(
					assert_array(problems)
					. override_failure_message(
						"seed %d day %d %s: %s" % [seed_value, day, speaker, problems]
					)
					. is_empty()
				)
				assert_str(line.label).is_not_empty()
				assert_bool(_locale.has(line.key)).is_true()
				for used in line.fragments:
					var pieces := used.split(".")
					var pack := (
						_registry.get_resource(HllContent.KIND_LINE_PACK, StringName(pieces[0]))
						as HllLinePack
					)
					assert_object(pack).is_not_null()
					var key := HllRegistry.loc_key(HllContent.KIND_LINE_PACK, pack.id, pieces[1])
					assert_bool(_locale.has(key)).is_true()


func test_every_fragment_renders_with_every_slot_filled() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED + 2)
	var rng := HllTestRng.new(seed_value)
	var rendered := 0
	for speaker in HllVariety.SPEAKERS:
		var source := _registry.get_resource(HllContent.KIND_LINE_PACK, speaker) as HllLinePack
		for fragment in source.fragments:
			var role := String(fragment["role"])
			var plain := fragment.duplicate()
			for field in ["topic", "event", "gag", "stage"]:
				plain.erase(field)
			var list: Array[Dictionary] = [plain]
			if role != HllLinePack.ROLE_CORE:
				list.append(HllVarietyFixtures.fragment("filler", "core", "A filler line."))
			var micro := HllVarietyFixtures.pack(speaker, list)
			var registry := HllContent.declare()
			registry.add(HllContent.KIND_LINE_PACK, micro)
			registry.add(
				HllContent.KIND_LINE_PACK,
				_registry.get_resource(HllContent.KIND_LINE_PACK, HllVariety.LEXICON)
			)
			var variety := HllVariety.new(registry, _locale)
			var found := false
			for day in 40:
				var state := _campaign(rng, day, seed_value)
				var line := variety.compose(speaker, Phase.Id.DAY, state, &"", false)
				(
					assert_array(_line_problems(line.text))
					. override_failure_message("%s.%s: %s" % [speaker, fragment["id"], line.text])
					. is_empty()
				)
				if line.fragments.has("%s.%s" % [speaker, fragment["id"]]):
					found = true
					break
			(
				assert_bool(found)
				. override_failure_message("%s.%s never rendered" % [speaker, fragment["id"]])
				. is_true()
			)
			rendered += 1
	assert_int(rendered).is_greater_equal(300)
