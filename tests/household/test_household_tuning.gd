extends GdUnitTestSuite
## The household tuning: the shipped values pass their own checks, and each kind of broken
## value is reported rather than run.


func test_shipped_tuning_is_valid() -> void:
	var tuning := HllHouseholdTuning.load_default()
	assert_object(tuning).is_not_null()
	assert_array(tuning.validate()).is_empty()


func test_tier_of_follows_the_floors() -> void:
	var tuning := HllHouseholdTuning.load_default()
	assert_int(tuning.tier_of(0.0)).is_equal(0)
	assert_int(tuning.tier_of(24.9)).is_equal(0)
	assert_int(tuning.tier_of(25.0)).is_equal(1)
	assert_int(tuning.tier_of(74.9)).is_equal(2)
	assert_int(tuning.tier_of(100.0)).is_equal(3)
	assert_int(tuning.tier_count()).is_equal(4)


func test_every_cause_has_a_delta_and_a_reason() -> void:
	var tuning := HllHouseholdTuning.load_default()
	for cause in HllSuspicion.CAUSES:
		assert_bool(tuning.cause_deltas.has(cause)).is_true()
		assert_bool(tuning.cause_reasons.has(cause)).is_true()
		assert_str(tuning.cause_reasons[cause]).contains("{delta}")


func test_every_power_has_text_and_a_battle_effect() -> void:
	var tuning := HllHouseholdTuning.load_default()
	assert_int(tuning.powers.size()).is_equal(3)
	for def in tuning.powers:
		assert_str(def.effect_text).is_not_empty()
		assert_str(def.cost_text).is_not_empty()
		assert_str(def.hint).is_not_empty()
		assert_bool(def.hp_delta != 0 or not def.grant_moves.is_empty()).is_true()


func test_granted_moves_exist_in_the_battle_data() -> void:
	var tuning := HllHouseholdTuning.load_default()
	for def in tuning.powers:
		for move_id in def.grant_moves:
			assert_bool(HllBattleData.baby_move_ids().has(move_id)).is_true()


func test_broken_values_are_reported() -> void:
	var cases: Array[Callable] = [
		func(t: HllHouseholdTuning) -> void: t.tier_floors = [50.0, 25.0],
		func(t: HllHouseholdTuning) -> void: t.supervision = [],
		func(t: HllHouseholdTuning) -> void: t.need_start = {},
		func(t: HllHouseholdTuning) -> void: t.need_low_below = 0.95,
		func(t: HllHouseholdTuning) -> void: t.need_restore = {},
		func(t: HllHouseholdTuning) -> void: t.routine_day = [],
		func(t: HllHouseholdTuning) -> void: t.cause_reasons = {},
		func(t: HllHouseholdTuning) -> void: t.power_slots = 0,
		func(t: HllHouseholdTuning) -> void: t.day_seconds = 1,
		func(t: HllHouseholdTuning) -> void: t.cry_cooldown_seconds = 0,
	]
	for broken in cases:
		var tuning := HllHouseholdTuning.load_default().duplicate(true) as HllHouseholdTuning
		broken.call(tuning)
		var problems := tuning.validate()
		assert_array(problems).is_not_empty()


func test_a_bad_routine_step_is_named() -> void:
	var tuning := HllHouseholdTuning.load_default().duplicate(true) as HllHouseholdTuning
	tuning.routine_day = [{"id": &"x", "label": "x", "room": &"attic", "from": 0, "to": 10}]
	var text := " ".join(tuning.validate())
	assert_str(text).contains("unknown room")


func test_engine_refuses_invalid_tuning() -> void:
	var tuning := HllHouseholdTuning.load_default().duplicate(true) as HllHouseholdTuning
	tuning.tier_floors = []
	var engine := HllHouseholdEngine.new()
	assert_str(engine.setup(1, tuning, [&"ana"])).contains("tuning is not valid")
	assert_str(engine.setup(1, null, [&"ana"])).is_not_empty()
