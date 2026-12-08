extends GdUnitTestSuite
## The world layer in the game (D210 to D219): one shared novelty history, the world's
## hooks on the phase machine, the day plan driving the household, reputation from the
## household, battle and story, and the ending at the end of the final adult stage.

const BABY: StringName = &"ana"
const PATH := "user://test_world_front.json"


func after_test() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))


func _campaign(seed_value: int = 11) -> CampaignState:
	var campaign := CampaignState.new()
	campaign.rng_seed = seed_value
	return campaign


func _front(campaign: CampaignState) -> HllWorldFront:
	var front := HllWorldFront.new()
	front.begin(campaign, HllVariety.new())
	return front


func _engine(seed_value: int) -> HllHouseholdEngine:
	var engine := HllHouseholdEngine.new()
	var babies: Array[StringName] = [BABY]
	assert_str(engine.setup(seed_value, HllHouseholdTuning.load_default(), babies)).is_empty()
	return engine


func test_one_novelty_history_serves_lines_days_and_endings() -> void:
	var front := _front(_campaign())
	assert_object(front.world.novelty.backend).is_same(front.variety.novelty)
	assert_bool(front.world.novelty.uses_backend()).is_true()
	assert_bool(front.ending_novelty.is_bridged()).is_true()
	var campaign := _campaign()
	assert_str(front.start_day(campaign, null)).is_empty()
	# The day's parts were marked in the shared history, not in the world's own counts.
	assert_int(front.world.novelty.size()).is_equal(0)
	var weather := String(front.plan["weather"])
	assert_int(front.variety.novelty.seen_count(&"day_weather", weather)).is_equal(1)


## 100 seeded days through the phase machine the game uses: the world starts each day
## when the machine enters DAY, the game applies the plan, and every phase composes the
## lines the story bubble and the narrator say. No day plan and no line repeats.
func test_a_hundred_seeded_days_repeat_no_day_plan_and_no_line() -> void:
	var campaign := _campaign(20261206)
	var front := _front(campaign)
	var engine := _engine(campaign.rng_seed)
	var machine := HllPhaseMachine.new(false)
	front.bind(machine)
	front.bind(machine)  # binding twice connects once
	var keys: Dictionary = {}
	var lines: Dictionary = {}
	var speakers: Array[StringName] = [&"narrator", &"parents", &"dog", &"neighbours"]
	var serial := machine.start(0).serial
	var deadline := Time.get_ticks_msec() + 120000
	for day in 100:
		if Time.get_ticks_msec() > deadline:
			fail("the 100 days took longer than 120 seconds (stopped at day %d)" % day)
			return
		campaign.day_index = day
		machine.day = day
		if day > 0:
			serial = machine.request(Phase.Id.DAY, serial).serial
		assert_int(int(front.world.plan["day"])).is_equal(day)
		assert_str(front.start_day(campaign, engine)).is_empty()
		var key := int(front.plan["key"])
		(
			assert_bool(keys.has(key))
			. override_failure_message("day %d repeats a plan" % day)
			. is_false()
		)
		keys[key] = day
		for phase: Phase.Id in [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN]:
			if phase != Phase.Id.DAY:
				serial = machine.request(phase, serial).serial
			var line := front.variety.compose(
				speakers[(day + int(phase)) % speakers.size()], phase, campaign
			)
			assert_object(line).is_not_null()
			assert_bool(line.fresh).is_true()
			(
				assert_bool(lines.has(line.text))
				. override_failure_message("day %d repeats '%s'" % [day, line.text])
				. is_false()
			)
			lines[line.text] = day
		serial = machine.request(Phase.Id.RESULT, serial).serial
	assert_int(keys.size()).is_equal(100)
	assert_int(lines.size()).is_equal(400)


func test_the_plan_drives_the_household_and_the_story() -> void:
	var campaign := _campaign(5)
	var front := _front(campaign)
	var engine := _engine(5)
	var rest_before := engine.needs_of(BABY).level(HllHouseholdTuning.NEED_REST)
	assert_str(front.start_day(campaign, engine)).is_empty()
	var effects: Dictionary = front.plan["effects"]
	var entry: Dictionary = engine.suspicion.log[engine.suspicion.log.size() - 1]
	assert_str(String(entry["cause"])).is_equal("day_plan")
	assert_float(engine.suspicion.value).is_equal_approx(
		maxf(HllWorldFront.suspicion_shift(effects), 0.0), 0.01
	)
	var rest_after := engine.needs_of(BABY).level(HllHouseholdTuning.NEED_REST)
	var energy := float(effects.get("baby_energy", 0.0)) * HllWorldFront.REST_PER_ENERGY
	assert_float(rest_after).is_equal_approx(clampf(rest_before + energy, 0.0, 1.0), 0.01)
	assert_int(int(campaign.get_q(&"plan_weather", 0))).is_equal(1)
	assert_str(String(campaign.get_q(&"plan_weather_line", ""))).is_not_empty()
	assert_str(front.title()).is_not_empty()
	assert_array(front.lines()).is_not_empty()
	# Asked again for the same day, nothing is applied twice.
	var logged := engine.suspicion.log.size()
	var journal := campaign.journal.size()
	assert_str(front.start_day(campaign, engine)).is_empty()
	assert_int(engine.suspicion.log.size()).is_equal(logged)
	assert_int(campaign.journal.size()).is_equal(journal)


func test_the_plan_pressure_is_bounded() -> void:
	assert_float(HllWorldFront.suspicion_shift({"parent_alert": 100.0})).is_equal(
		HllWorldFront.MAX_SHIFT
	)
	assert_float(HllWorldFront.suspicion_shift({"parent_alert": -100.0})).is_equal(
		-HllWorldFront.MAX_SHIFT
	)
	assert_float(HllWorldFront.suspicion_shift({})).is_equal(0.0)


func test_a_day_out_of_range_is_refused_and_changes_nothing() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	campaign.day_index = HllSaveCodec.MAX_DAY + 1
	assert_str(front.start_day(campaign, null)).is_not_empty()
	assert_dict(front.plan).is_empty()


func test_household_verbs_feed_discovery_and_reputation() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	front.start_day(campaign, null)
	var found: Array[Dictionary] = []
	for i in 10:
		found.append_array(front.note_verb(&"climb", &"", BABY, campaign))
	assert_int(int(front.world.tree.counters.get(&"climbed", 0))).is_equal(10)
	assert_int(front.reputation.recorded).is_greater(0)
	assert_array(front.reputation.actors()).contains([BABY])
	# The cookie verb is reported most specific first.
	var before := front.reputation.recorded
	front.note_verb(&"take", &"cookie", BABY, campaign)
	assert_int(front.reputation.recorded).is_equal(before + 1)
	# An unknown verb changes nothing.
	before = front.reputation.recorded
	assert_array(front.note_verb(&"juggle", &"", BABY, campaign)).is_empty()
	assert_int(front.reputation.recorded).is_equal(before)
	for line in front.notes():
		assert_str(line).is_not_empty()


func test_nights_feed_discovery_reputation_and_the_boss_count() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	var actors: Array[StringName] = [BABY, &"bo"]
	var log: Array[Dictionary] = [
		{"type": &"combo", "actor": BABY, "target": &"bo"},
		{"type": &"revived", "actor": &"bo", "target": BABY},
	]
	front.note_night(&"won", actors, campaign, log)
	assert_int(int(campaign.get_q(HllWorldFront.Q_BOSSES, 0))).is_equal(1)
	assert_int(int(front.world.tree.counters.get(&"fight_won", 0))).is_equal(1)
	assert_int(front.reputation.recorded).is_greater_equal(6)
	front.note_night(&"lost", actors, campaign)
	assert_int(int(campaign.get_q(HllWorldFront.Q_BOSSES, 0))).is_equal(1)
	var before := front.reputation.recorded
	front.note_night(&"abandoned", actors, campaign)
	assert_int(front.reputation.recorded).is_equal(before)


func test_dawn_results_feed_reputation_and_the_suspicion_peak() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	var engine := _engine(3)
	engine.escape.dawn_results.append({"actor": BABY, "result": &"clean", "why": "x"})
	engine.suspicion.value = 37.2
	front.note_dawn(campaign, engine)
	assert_int(int(front.world.tree.counters.get(&"sneaked_past_parent", 0))).is_equal(1)
	assert_int(int(campaign.get_q(HllWorldFront.Q_PEAK, 0))).is_equal(38)
	engine.suspicion.value = 5.0
	front.note_dawn(campaign, engine)
	assert_int(int(campaign.get_q(HllWorldFront.Q_PEAK, 0))).is_equal(38)


func test_story_choices_become_deeds_once() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	var actors: Array[StringName] = [BABY]
	campaign.log_event(&"storylet", &"day_cookie_heist", {"phase": 0})
	campaign.log_event(&"choice", &"day_cookie_heist", {"index": 1})
	assert_int(front.note_story(campaign, actors)).is_equal(1)
	assert_int(front.note_story(campaign, actors)).is_equal(0)


func test_the_sections_round_trip_through_the_save() -> void:
	var campaign := _campaign(77)
	var front := _front(campaign)
	front.start_day(campaign, null)
	front.note_verb(&"hug", &"", BABY, campaign)
	front.variety.compose(&"narrator", Phase.Id.DAY, campaign)
	var state := HllWorldFixtures.through_save_text(front.state())
	assert_str(HllSchema.validate(state, HllWorldSections.state_spec())).is_empty()
	var back := HllWorldFront.new()
	back.begin(campaign, HllVariety.new(), state)
	assert_that(HllWorldFixtures.through_save_text(back.state())).is_equal(state)
	assert_object(back.world.novelty.backend).is_same(back.variety.novelty)


func test_the_finale_waits_for_the_end_of_the_adult_stage() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	var legacy := HllLegacy.new()
	legacy.register_actor(BABY, 0)
	var final_index := HllStageCatalogue.load_default().final_index()
	var actors: Array[StringName] = [BABY]
	assert_bool(front.finale_ready(campaign, legacy, final_index, actors)).is_false()
	legacy.stages[BABY] = {"stage": final_index, "since_day": 4}
	campaign.day_index = 4 + HllWorldFront.ADULT_DAYS - 1
	assert_bool(front.finale_ready(campaign, legacy, final_index, actors)).is_false()
	campaign.day_index += 1
	assert_bool(front.finale_ready(campaign, legacy, final_index, actors)).is_true()
	front.reputation.final = {"ending": "the_blob", "generation": 1, "lines": []}
	assert_bool(front.finale_ready(campaign, legacy, final_index, actors)).is_false()


func test_a_refused_handoff_changes_nothing_and_can_be_tried_again() -> void:
	var campaign := _campaign()
	var front := _front(campaign)
	front.note_verb(&"hug", &"", BABY, campaign)
	var refuse := HllEndingTransition.from_callable(
		func(_p: String, _d: Dictionary, _e: StringName) -> Dictionary:
			return {"ok": false, "status": 3, "message": "no", "payload": {}}
	)
	var party := [{"id": BABY, "name": "Ana"}]
	var payload := HllSaveSamples.payload()
	var done := front.finish_generation(PATH, payload, party, campaign, 1, refuse)
	assert_bool(done.ok()).is_false()
	assert_bool(front.reputation.final.is_empty()).is_true()
	assert_array(front.epilogue_lines).is_empty()
	var accept := HllEndingTransition.from_callable(
		func(_p: String, sent: Dictionary, _e: StringName) -> Dictionary:
			return {"ok": true, "status": 0, "message": "", "payload": sent}
	)
	done = front.finish_generation(PATH, payload, party, campaign, 1, accept)
	assert_bool(done.ok()).is_true()
	assert_array(front.epilogue_lines).is_not_empty()
	assert_bool(done.payload.has("reputation")).is_true()
	assert_bool(done.payload.has("variety")).is_true()


## The real handoff: the ending is earned, the finished game archived and the next
## generation written with the world carried and the reputation fresh.
func test_the_real_handoff_writes_the_next_generation() -> void:
	var payload := HllProgressionSamples.finished_payload()
	var objects := HllSave.from_payload(HllSaveCodec.revive(HllSaveCodec.plain_data(payload)))
	var campaign: CampaignState = objects["campaign"]
	var front := HllWorldFront.new()
	front.begin(campaign, HllVariety.new(), objects["sections"])
	front.start_day(campaign, null)
	front.note_night(&"won", [BABY] as Array[StringName], campaign)
	payload.merge(front.state(), true)
	var done := front.finish_generation(PATH, payload, [{"id": BABY, "name": "Ana"}], campaign, 1)
	assert_bool(done.ok()).override_failure_message(done.message).is_true()
	var next := HllSave.load_result(PATH)
	assert_bool(next.ok()).is_true()
	assert_int(int(next.payload["legacy"]["generation"])).is_equal(2)
	assert_str(String(next.payload["legacy"]["ending"])).is_equal(
		String(front.reputation.final["ending"])
	)
	assert_that(next.payload["reputation"]).is_equal(
		HllSaveCodec.revive(HllReputation.default_dict())
	)
	assert_int(int(next.payload["world"]["memory"]["generation"])).is_equal(2)
	assert_dict(next.payload["world"]["plan"]).is_empty()
	assert_bool(HllSaveStore.exists(HllGenerationTransition.archive_path(PATH, 1))).is_true()


## Seeded property: whatever the party did, the ending is one of the shipped endings, the
## same play earns the same ending, and the epilogue is told.
func test_seeded_campaigns_always_earn_one_shipped_ending() -> void:
	var verbs: Array[StringName] = [
		&"take", &"eat", &"hug", &"climb", &"hide", &"break_vase", &"nap"
	]
	var outcomes: Array[StringName] = [&"won", &"lost", &"abandoned"]
	var accept := HllEndingTransition.from_callable(
		func(_p: String, sent: Dictionary, _e: StringName) -> Dictionary:
			return {"ok": true, "status": 0, "message": "", "payload": sent}
	)
	var ids := HllInheritance.load_default().endings
	for run in 12:
		var endings: Array[String] = []
		for repeat in 2:
			var rng := HllTestRng.new(9000 + run)
			var campaign := _campaign(run + 1)
			var front := _front(campaign)
			var actors: Array[StringName] = [BABY]
			for day in 8:
				campaign.day_index = day
				front.start_day(campaign, null)
				for i in rng.int_in(0, 6):
					front.note_verb(rng.pick(verbs), &"", BABY, campaign)
				front.note_night(rng.pick(outcomes), actors, campaign)
			var done := front.finish_generation(
				PATH, HllSaveSamples.payload(), [{"id": BABY, "name": "Ana"}], campaign, 1, accept
			)
			assert_bool(done.ok()).override_failure_message(done.message).is_true()
			var ending := String(front.reputation.final["ending"])
			assert_bool(ids.has(StringName(ending))).is_true()
			assert_array(front.epilogue_lines).is_not_empty()
			endings.append(ending)
		assert_str(endings[0]).is_equal(endings[1])
