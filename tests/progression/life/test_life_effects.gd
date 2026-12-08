extends GdUnitTestSuite
## The life stage's household rules and the elders' help as numbers the engines read (D225):
## a rule starts from what the day held, lasts its duration, and its counterplay works; the
## elders' help eases the household and mends the fighters.

var effects: HllLifeEffects
var catalogue: HllStageCatalogue
var state: CampaignState


func before_test() -> void:
	effects = HllLifeEffects.load_default()
	catalogue = HllStageCatalogue.load_default()
	state = CampaignState.new()


func _feed(times: int) -> void:
	for i in times:
		HllLifeEffects.note_verb(state, &"feed")


func test_the_shipped_data_covers_every_household_rule_of_every_stage() -> void:
	assert_array(effects.problems).is_empty()
	assert_array(effects.problems_with(catalogue)).is_empty()


func test_many_bottles_by_day_make_diaper_bombs_the_next_night() -> void:
	state.day_index = 4
	_feed(3)
	effects.end_day(state, catalogue, 0)
	effects.refresh(state, catalogue, 0, 0.0, 5)
	assert_int(effects.bomb_damage).is_greater(0)
	assert_int(int(state.get_q(&"life_night_diaper_bombs", 0))).is_equal(2)
	var lines := effects.explain()
	assert_bool(lines.any(func(l: String) -> bool: return l.contains("Burp"))).is_true()
	# The rule lasts one day: the day after it is gone.
	effects.end_day(state, catalogue, 0)
	effects.refresh(state, catalogue, 0, 0.0, 6)
	assert_int(effects.bomb_damage).is_equal(0)
	assert_int(int(state.get_q(&"life_night_diaper_bombs", -1))).is_equal(0)


func test_two_bottles_are_not_enough_and_the_tally_starts_again_each_day() -> void:
	_feed(2)
	effects.end_day(state, catalogue, 0)
	effects.refresh(state, catalogue, 0, 0.0, 1)
	assert_int(effects.bomb_damage).is_equal(0)
	for key: StringName in state.qualities:
		assert_bool(String(key).begins_with(HllLifeEffects.TALLY_PREFIX)).is_false()


func test_a_skipped_nap_makes_cries_louder_and_a_nap_is_the_counterplay() -> void:
	effects.end_day(state, catalogue, 0)
	effects.refresh(state, catalogue, 0, 0.0, 1)
	assert_float(effects.cry_scale).is_greater(1.0)
	state.day_index = 1
	HllLifeEffects.note_verb(state, &"nap")
	effects.end_day(state, catalogue, 0)
	effects.refresh(state, catalogue, 0, 0.0, 3)
	assert_float(effects.cry_scale).is_equal(1.0)


func test_rules_that_always_hold_follow_the_scene_stage() -> void:
	effects.refresh(state, catalogue, 0, 0.0, 0)
	assert_int(effects.tier_shift).is_equal(0)
	var baby_ids: Array = effects.active.map(func(r: Dictionary) -> String: return String(r["id"]))
	assert_array(baby_ids).contains(["crib_bars", "parents_hover"])
	effects.refresh(state, catalogue, 3, 0.0, 0)
	var teen_ids: Array = effects.active.map(func(r: Dictionary) -> String: return String(r["id"]))
	assert_array(teen_ids).contains(["phone_buzz"])
	assert_float(effects.out_scale).is_less(1.0)


func test_elders_help_eases_suspicion_calms_faster_and_mends_in_battle() -> void:
	effects.refresh(state, catalogue, 0, 0.0, 0)
	var alone := effects.suspicion_scale
	effects.refresh(state, catalogue, 0, 1.0, 0)
	assert_float(effects.suspicion_scale).is_less(alone)
	assert_float(effects.calm_scale).is_greater(1.0)
	assert_float(effects.heal_share).is_greater(0.0)
	effects.refresh(state, catalogue, 0, 7.0, 0)
	assert_float(effects.elder_help).is_equal(1.0)


func test_household_verbs_map_to_stage_verbs() -> void:
	assert_str(String(effects.stage_verb(&"take", &"baby"))).is_equal("grab")
	assert_str(String(effects.stage_verb(&"climb", &"teen"))).is_equal("sneak_out")
	assert_str(String(effects.stage_verb(&"nap", &"baby"))).is_empty()
	assert_str(String(effects.stage_verb(&"take", &"giant"))).is_empty()


func test_bad_data_is_reported() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(HllLifeEffects.PATH))
	raw = HllSaveCodec.revive(raw)
	var cases: Array[Callable] = [
		func(r: Dictionary) -> void: r["triggers"]["milk_rush"]["kind"] = "sometimes",
		func(r: Dictionary) -> void: r["triggers"]["milk_rush"]["verb"] = "juggle",
		func(r: Dictionary) -> void: (r["triggers"]["milk_rush"] as Dictionary).erase("count"),
		func(r: Dictionary) -> void: r["triggers"]["homework_hour"]["span"] = 9,
		func(r: Dictionary) -> void: r["stats"]["grumpy"]["stat"] = "luck",
		func(r: Dictionary) -> void: r["limits"]["cry_scale"] = [3.0, 1.0],
		func(r: Dictionary) -> void: r["elder"]["battle_heal"] = 0.9,
		func(r: Dictionary) -> void: r.erase("stage_verbs"),
	]
	for mutate in cases:
		var bad := raw.duplicate(true)
		mutate.call(bad)
		assert_bool(HllLifeEffects.from_dict(bad).is_valid()).is_false()
	var extra := raw.duplicate(true)
	extra["triggers"]["no_such_rule"] = {"kind": "always"}
	assert_array(HllLifeEffects.from_dict(extra).problems_with(catalogue)).is_not_empty()
	var verbs := raw.duplicate(true)
	verbs["stage_verbs"]["take"]["baby"] = "fly"
	assert_array(HllLifeEffects.from_dict(verbs).problems_with(catalogue)).is_not_empty()


func test_the_numbers_stay_in_their_limits_for_any_day_property() -> void:
	var verbs := HllHouseholdState.VERBS
	for round_index in HllFuzz.env_iterations(40):
		var rng := HllTestRng.new(HllFuzz.env_seed(91) + round_index)
		var fresh := CampaignState.new()
		for day in 6:
			fresh.day_index = day
			for i in rng.int_in(0, 12):
				HllLifeEffects.note_verb(fresh, verbs[rng.int_in(0, verbs.size() - 1)])
			var stage := rng.int_in(0, catalogue.final_index())
			effects.end_day(fresh, catalogue, stage)
			effects.refresh(fresh, catalogue, stage, rng.float_in(0.0, 1.0), day + 1)
			assert_float(effects.suspicion_scale).is_between(0.4, 2.0)
			assert_int(effects.tier_shift).is_between(0, 1)
			assert_float(effects.cry_scale).is_between(1.0, 2.0)
			assert_int(effects.bomb_damage).is_between(0, 16)
			assert_float(effects.out_scale).is_between(0.7, 1.0)
		var again := HllLifeEffects.load_default()
		again.refresh(fresh, catalogue, 0, 0.5, 6)
		effects.refresh(fresh, catalogue, 0, 0.5, 6)
		assert_array(again.active).is_equal(effects.active)
