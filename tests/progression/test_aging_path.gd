extends GdUnitTestSuite
## Aging: one path, the stage transition at dawn, driven by play progress and never by a short
## session or time alone; a transition changes only the stage; mixed-age parties always get a
## valid result.

var catalogue: HllStageCatalogue
var rules: HllAgeRules
var legacy: HllLegacy
var book: HllStageBook
var state: CampaignState


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	rules = HllAgeRules.load_default()
	legacy = HllLegacy.new()
	legacy.register_actor(&"ana", 0)
	book = HllStageBook.new()
	state = CampaignState.new()


func _prime() -> HllStageSignals:
	var start := HllStageSignals.new()
	book.enter_stage(&"ana", 0, start)
	return start


func _step(now: HllStageSignals, phase: Phase.Id = Phase.Id.DAWN) -> HllStageTransition:
	return HllStageTransition.try_advance(catalogue, rules, legacy, book, &"ana", state, now, phase)


func test_the_shipped_stages_are_valid_and_use_the_five_stage_ids() -> void:
	assert_array(rules.problems).is_empty()
	assert_int(rules.stage_count()).is_equal(5)
	var ids: Array[String] = []
	for i in rules.stage_count():
		ids.append(String(rules.stage_id(i)))
	assert_array(ids).is_equal(["baby", "toddler", "kid", "teen", "adult"])
	assert_int(rules.index_of(&"adult")).is_equal(rules.final_index())
	assert_int(rules.index_of(&"infancy")).is_equal(-1)
	assert_str(String(rules.stage_id(99))).is_empty()


func test_the_stage_catalogue_and_the_age_rules_name_the_same_stages() -> void:
	assert_array(catalogue.problems_with(rules)).is_empty()
	for i in rules.stage_count():
		assert_str(String(catalogue.at(i).id)).is_equal(String(rules.stage_id(i)))


func test_a_character_advances_at_dawn_when_play_says_so() -> void:
	var baby := catalogue.at(0)
	var start := _prime()
	state.day_index = baby.min_days
	var step := _step(HllStageSamples.full_gain(baby, start))
	assert_bool(step.advanced()).is_true()
	assert_int(legacy.stage_of(&"ana")).is_equal(1)
	assert_int(state.get_q(&"stage_ana")).is_equal(1)
	assert_str(String(state.journal.back()["kind"])).is_equal("age")


func test_a_short_session_never_ages_anyone() -> void:
	var baby := catalogue.at(0)
	var start := _prime()
	state.day_index = baby.min_days
	for phase: Phase.Id in [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.RESULT]:
		var step := _step(HllStageSamples.full_gain(baby, start), phase)
		assert_int(step.status).is_equal(HllStageTransition.Status.WRONG_PHASE)
	assert_int(legacy.stage_of(&"ana")).is_equal(0)
	assert_array(state.journal).is_empty()


func test_time_alone_and_many_short_sessions_do_not_age_anyone() -> void:
	var start := _prime()
	var memory := HllMemory.new()
	for session in 50:
		memory.learn(StringName("m%d" % session), state)
	assert_float(float(state.get_q(HllMemory.AGE_QUALITY, 0.0))).is_equal(0.0)
	state.day_index = 400
	var step := _step(start)
	assert_int(step.status).is_equal(HllStageTransition.Status.NOT_YET)
	assert_int(step.pacing.check).is_equal(HllStagePacing.Check.NEEDS_PROGRESS)
	assert_int(legacy.stage_of(&"ana")).is_equal(0)


func test_a_step_is_not_repeated_and_the_final_stage_stops() -> void:
	var baby := catalogue.at(0)
	var start := _prime()
	state.day_index = baby.min_days
	assert_bool(_step(HllStageSamples.full_gain(baby, start)).advanced()).is_true()
	var again := _step(HllStageSamples.full_gain(baby, start))
	assert_bool(again.advanced()).is_false()
	legacy.stages[&"ana"] = {"stage": rules.final_index(), "since_day": 0}
	var last := _step(HllStageSamples.signals(999.0, 999.0, 999.0, 999.0))
	assert_bool(last.advanced()).is_false()
	assert_int(legacy.stage_of(&"ana")).is_equal(rules.final_index())


func test_an_unknown_character_is_refused() -> void:
	var step := HllStageTransition.try_advance(
		catalogue, rules, legacy, book, &"ghost", state, HllStageSignals.new(), Phase.Id.DAWN
	)
	assert_int(step.status).is_equal(HllStageTransition.Status.UNKNOWN_ACTOR)
	assert_dict(legacy.stages).has_size(1)


func test_the_transition_preserves_identity_memories_collections_and_save_data() -> void:
	var baby := catalogue.at(0)
	var start := _prime()
	state.day_index = baby.min_days
	var memory := HllMemory.new()
	memory.learn(&"friend_biscuit", state, 0.8)
	var player := HllPlayerData.new()
	player.display_name = "Ana"
	player.look = HllLook.from_legacy(3, 5)
	player.unlock(&"hat_party")
	var progress := HllCampaignProgress.new()
	progress.award("g1_d1_night_battle_a1", &"night_battle", &"won", [&"ana"])
	var identity := player.to_dict().duplicate(true)
	var memory_before := memory.to_dict().duplicate(true)
	var progress_before := progress.to_dict().duplicate(true)
	var qualities := state.qualities.duplicate()
	assert_bool(_step(HllStageSamples.full_gain(baby, start)).advanced()).is_true()
	assert_dict(player.to_dict()).is_equal(identity)
	assert_dict(memory.to_dict()).is_equal(memory_before)
	assert_dict(progress.to_dict()).is_equal(progress_before)
	for key: StringName in qualities:
		assert_that(state.qualities[key]).is_equal(qualities[key])
	var saved := HllSaveCodec.revive(HllSaveCodec.plain_data(legacy.to_dict())) as Dictionary
	assert_str(HllSchema.validate(saved, HllLegacy.schema())).is_empty()
	assert_dict(HllLegacy.from_dict(saved).to_dict()).is_equal(legacy.to_dict())


func test_milestones_count_only_set_milestone_flags() -> void:
	state.set_q(&"milestone_a", true)
	state.set_q(&"milestone_b", false)
	state.set_q(&"not_a_milestone", true)
	assert_int(HllAgeRules.count_milestones(state)).is_equal(1)


func test_bad_stage_data_is_reported() -> void:
	var bad := {
		"version": 2,
		"trigger": {"boundary": "noon"},
		"stages": [{"id": "a"}, {"id": "a"}],
		"party": {"max_peer_gap": 1, "mentor_power_scale": 0.5, "minor_assist_bonus": 0.1},
	}
	assert_int(HllAgeRules.from_dict(bad).problems.size()).is_equal(2)
	assert_bool(HllAgeRules.from_dict({}).is_valid()).is_false()
	var single := bad.duplicate(true)
	single["trigger"]["boundary"] = "dawn"
	single["stages"] = [{"id": "a"}]
	assert_bool(HllAgeRules.from_dict(single).is_valid()).is_false()
	var old := bad.duplicate(true)
	old["version"] = 1
	assert_bool(HllAgeRules.from_dict(old).is_valid()).is_false()


func test_registering_a_character_checks_the_id_and_the_party_size() -> void:
	assert_bool(legacy.register_actor(&"Bad Id", 0)).is_false()
	for i in HllLegacy.MAX_ACTORS:
		legacy.register_actor(StringName("c%d" % i), 0)
	assert_bool(legacy.register_actor(&"one_too_many", 0)).is_false()
	assert_bool(legacy.register_actor(&"ana", 5)).is_true()
	assert_int(legacy.since_day_of(&"ana")).is_equal(0)


# --- mixed-age parties -------------------------------------------------------------------


func test_a_party_at_one_stage_plays_as_peers() -> void:
	var party := HllMixedParty.resolve(rules, {&"ana": 2, &"bo": 2})
	assert_bool(party.ok()).is_true()
	assert_bool(party.mixed).is_false()
	assert_int(party.scene_stage).is_equal(2)
	for actor in [&"ana", &"bo"]:
		assert_str(String(party.members[actor]["role"])).is_equal("peer")
		assert_float(party.members[actor]["power_scale"]).is_equal(1.0)


func test_friends_a_stage_apart_stay_peers_in_the_younger_ones_scene() -> void:
	var party := HllMixedParty.resolve(rules, {&"ana": 1, &"bo": 2})
	assert_bool(party.mixed).is_true()
	assert_int(party.scene_stage).is_equal(1)
	assert_str(String(party.members[&"bo"]["role"])).is_equal("peer")
	assert_float(party.members[&"ana"]["assist_bonus"]).is_equal(0.0)


func test_a_far_older_friend_becomes_a_mentor_with_less_power_and_helps_the_youngest() -> void:
	var party := HllMixedParty.resolve(rules, {&"ana": 0, &"bo": 4, &"cy": 0, &"di": 1})
	assert_bool(party.ok()).is_true()
	assert_int(party.scene_stage).is_equal(0)
	assert_int(party.oldest_stage).is_equal(4)
	assert_str(String(party.members[&"bo"]["role"])).is_equal("mentor")
	assert_float(party.members[&"bo"]["power_scale"]).is_equal(rules.mentor_power_scale)
	assert_float(party.members[&"ana"]["assist_bonus"]).is_equal(rules.minor_assist_bonus)
	assert_float(party.members[&"di"]["assist_bonus"]).is_equal(0.0)
	assert_array(party.members.keys()).is_equal([&"ana", &"bo", &"cy", &"di"])


func test_a_party_of_one_is_valid_and_a_bad_party_is_refused_with_a_reason() -> void:
	assert_bool(HllMixedParty.resolve(rules, {&"ana": 3}).ok()).is_true()
	assert_int(HllMixedParty.resolve(rules, {}).status).is_equal(HllMixedParty.Status.EMPTY)
	var big: Dictionary = {}
	for i in 7:
		big[StringName("c%d" % i)] = 0
	assert_int(HllMixedParty.resolve(rules, big).status).is_equal(HllMixedParty.Status.TOO_MANY)
	for stage: Variant in [-1, 5, "1", 1.5, null]:
		var refused := HllMixedParty.resolve(rules, {&"ana": stage})
		assert_int(refused.status).is_equal(HllMixedParty.Status.BAD_STAGE)
		assert_dict(refused.members).is_empty()


func test_every_mix_of_stages_gives_a_valid_result_property() -> void:
	for round_index in HllFuzz.env_iterations(60):
		var rng := HllTestRng.new(HllFuzz.env_seed(77) + round_index)
		var stages: Dictionary = {}
		for i in rng.int_in(1, HllMixedParty.MAX_PARTY):
			stages[StringName("c%d" % i)] = rng.int_in(0, rules.final_index())
		var party := HllMixedParty.resolve(rules, stages)
		assert_bool(party.ok()).is_true()
		assert_int(party.members.size()).is_equal(stages.size())
		assert_int(party.scene_stage).is_equal(stages.values().min())
		var again := HllMixedParty.resolve(rules, stages)
		assert_dict(again.members).is_equal(party.members)
		for actor: StringName in party.members:
			var member: Dictionary = party.members[actor]
			assert_float(member["power_scale"]).is_between(0.1, 1.0)
			if member["role"] == &"mentor":
				assert_int(int(stages[actor]) - party.scene_stage).is_greater(rules.max_peer_gap)
