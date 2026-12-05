extends GdUnitTestSuite
## Age stages: the trigger is days, milestones and the dawn boundary, never a short session;
## a transition changes only the stage; mixed-age parties always get a valid result.

var rules: HllAgeRules
var legacy: HllLegacy
var state: CampaignState


func before_test() -> void:
	rules = HllAgeRules.load_default()
	legacy = HllLegacy.new()
	legacy.register_actor(&"ana", 0)
	state = CampaignState.new()


func _ready_for_toddler() -> void:
	state.set_q(HllMemory.AGE_QUALITY, 14.0)
	state.set_q(&"milestone_first_escape", true)
	state.day_index = 14


func test_the_shipped_stages_are_valid_and_start_at_infancy() -> void:
	assert_array(rules.problems).is_empty()
	assert_int(rules.stage_count()).is_equal(5)
	assert_str(String(rules.stage_id(0))).is_equal("infancy")
	assert_int(rules.index_of(&"adulthood")).is_equal(rules.final_index())
	assert_bool(rules.is_committed(0)).is_true()
	assert_bool(rules.is_committed(1)).is_false()
	assert_str(String(rules.stage_id(99))).is_empty()


func test_a_character_advances_at_dawn_when_days_and_milestones_are_met() -> void:
	_ready_for_toddler()
	var step := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_bool(step.advanced()).is_true()
	assert_int(step.from_stage).is_equal(0)
	assert_int(step.to_stage).is_equal(1)
	assert_int(legacy.stage_of(&"ana")).is_equal(1)
	assert_int(legacy.since_day_of(&"ana")).is_equal(14)
	assert_int(state.get_q(&"stage_ana")).is_equal(1)
	assert_str(String(state.journal.back()["kind"])).is_equal("age")


func test_a_short_session_never_ages_anyone() -> void:
	_ready_for_toddler()
	for phase: Phase.Id in [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.RESULT]:
		var step := HllAgeTransition.try_advance(rules, legacy, &"ana", state, phase)
		assert_int(step.check).is_equal(HllAgeRules.Check.WRONG_PHASE)
	assert_int(legacy.stage_of(&"ana")).is_equal(0)
	assert_array(state.journal).is_empty()


func test_playing_many_short_sessions_does_not_move_the_day_count() -> void:
	var memory := HllMemory.new()
	for session in 50:
		memory.learn(StringName("m%d" % session), state)
	assert_float(float(state.get_q(HllMemory.AGE_QUALITY, 0.0))).is_equal(0.0)
	var step := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_int(step.check).is_equal(HllAgeRules.Check.TOO_YOUNG)


func test_each_requirement_blocks_on_its_own() -> void:
	state.set_q(HllMemory.AGE_QUALITY, 13.0)
	state.set_q(&"milestone_a", true)
	var young := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_int(young.check).is_equal(HllAgeRules.Check.TOO_YOUNG)
	state.set_q(HllMemory.AGE_QUALITY, 14.0)
	state.set_q(&"milestone_a", false)
	var lacking := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_int(lacking.check).is_equal(HllAgeRules.Check.NEEDS_MILESTONES)
	state.set_q(&"milestone_a", true)
	state.day_index = 1
	legacy.stages[&"ana"] = {"stage": 0, "since_day": 0}
	var cooling := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_int(cooling.check).is_equal(HllAgeRules.Check.COOLING_DOWN)
	assert_int(legacy.stage_of(&"ana")).is_equal(0)


func test_a_step_is_not_repeated_and_the_final_stage_stops() -> void:
	_ready_for_toddler()
	HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	var again := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_bool(again.advanced()).is_false()
	legacy.stages[&"ana"] = {"stage": rules.final_index(), "since_day": 0}
	state.set_q(HllMemory.AGE_QUALITY, 9999.0)
	var last := HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
	assert_int(last.check).is_equal(HllAgeRules.Check.FINAL_STAGE)


func test_an_unknown_character_is_refused() -> void:
	var step := HllAgeTransition.try_advance(rules, legacy, &"ghost", state, Phase.Id.DAWN)
	assert_int(step.status).is_equal(HllAgeTransition.Status.UNKNOWN_ACTOR)
	assert_dict(legacy.stages).has_size(1)


func test_the_transition_preserves_identity_memories_collections_and_save_data() -> void:
	_ready_for_toddler()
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
	HllAgeTransition.try_advance(rules, legacy, &"ana", state, Phase.Id.DAWN)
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
		"version": 1,
		"trigger": {"boundary": "noon", "min_days_between": 1},
		"stages":
		[
			{"id": "a", "min_age_days": 0, "milestones": 0, "committed": true},
			{"id": "a", "min_age_days": 0, "milestones": 0, "committed": false},
		],
		"party": {"max_peer_gap": 1, "mentor_power_scale": 0.5, "minor_assist_bonus": 0.1},
	}
	assert_int(HllAgeRules.from_dict(bad).problems.size()).is_equal(3)
	assert_bool(HllAgeRules.from_dict({}).is_valid()).is_false()
	var single := bad.duplicate(true)
	single["trigger"]["boundary"] = "dawn"
	single["stages"] = [{"id": "a", "min_age_days": 5, "milestones": 0, "committed": true}]
	assert_bool(HllAgeRules.from_dict(single).is_valid()).is_false()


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
