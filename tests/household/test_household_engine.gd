# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The household engine as a trust boundary and as a deterministic machine: hostile
## requests are refused without effect, repeated ids are answered once, the ledger is the only
## owner of items, and the same seed with the same inputs gives the same household.

const ANA: StringName = HouseholdFixture.ANA
const BO: StringName = HouseholdFixture.BO


func _snapshot(fx: HouseholdFixture) -> Dictionary:
	return {
		"state": HllSaveCodec.plain_data(fx.engine.to_dict()),
		"items": fx.engine.ledger.to_dict(),
	}


# --- setup -------------------------------------------------------------------------


func test_setup_refuses_bad_parties() -> void:
	var tuning := HllHouseholdTuning.load_default()
	var engine := HllHouseholdEngine.new()
	assert_str(engine.setup(1, tuning, [] as Array[StringName])).contains("1 to 6")
	var seven: Array[StringName] = [&"a", &"b", &"c", &"d", &"e", &"f", &"g"]
	assert_str(engine.setup(1, tuning, seven)).contains("1 to 6")
	assert_str(engine.setup(1, tuning, [&"Bad Id"] as Array[StringName])).is_not_empty()
	assert_str(engine.setup(1, tuning, [&"a", &"a"] as Array[StringName])).is_not_empty()
	assert_str(engine.setup(1, tuning, [&"a", &"b"] as Array[StringName])).is_empty()


func test_a_new_household_starts_calm_with_the_house_stocked() -> void:
	var fx := HouseholdFixture.new()
	assert_int(fx.engine.phase).is_equal(Phase.Id.DAY)
	assert_float(fx.engine.suspicion.value).is_equal(0.0)
	assert_int(fx.engine.ledger.items_at(HllHouseItems.SPOT_JAR).size()).is_equal(3)
	assert_int(fx.engine.ledger.items_at(HllHouseItems.SPOT_CHEST).size()).is_equal(2)
	assert_str(fx.engine.ledger.spot_of(&"flashlight")).is_equal("nursery_shelf")
	assert_str(fx.engine.ledger.spot_of(&"blanket_ana")).is_equal("nursery_floor")
	assert_array(fx.engine.check_invariants()).is_empty()


# --- requests: shape --------------------------------------------------------------------


func test_malformed_payloads_are_refused_and_change_nothing() -> void:
	var fx := HouseholdFixture.new()
	var before := _snapshot(fx)
	var payloads: Array = [
		null,
		"take",
		42,
		[],
		{},
		{"id": "", "verb": "take"},
		{"id": 5, "verb": "take"},
		{"id": "r1"},
		{"id": "r1", "verb": 7},
		{"id": "r1", "verb": "fly"},
		{"id": "r1", "verb": "take", "item": 3},
		{"id": "r1", "verb": "take", "item": "Bad Item"},
		{"id": "r1", "verb": "take", "item": "cookie_1", "extra": "x"},
		{"id": "x".repeat(65), "verb": "take", "item": "cookie_1"},
		{"id": "r1", "verb": "take", "item": "a".repeat(80)},
		{"id": "r1", "verb": "drop", "item": "flashlight", "spot": {"deep": 1}},
		{"id": "r1", "verb": "assist", "target": ["ana"]},
	]
	for payload in payloads:
		var answer := fx.send_full(ANA, &"kitchen", payload)
		assert_int(answer.code).is_equal(HllHouseholdResult.Code.INVALID)
		assert_str(answer.reason).is_not_empty()
	assert_dict(_snapshot(fx)).is_equal(before)


func test_bad_hosts_arguments_are_refused() -> void:
	var fx := HouseholdFixture.new()
	var before := _snapshot(fx)
	var payload := fx.req("take", "cookie_1")
	assert_int(fx.engine.handle(&"stranger", 0, &"kitchen", 1.0, payload).code).is_equal(
		HllHouseholdResult.Code.UNKNOWN_ACTOR
	)
	assert_int(fx.engine.handle(ANA, 0, &"attic", 1.0, fx.req("take", "cookie_1")).code).is_equal(
		HllHouseholdResult.Code.INVALID
	)
	assert_int(fx.engine.handle(ANA, 0, &"kitchen", NAN, fx.req("take", "cookie_1")).code).is_equal(
		HllHouseholdResult.Code.INVALID
	)
	(
		assert_int(fx.engine.handle(ANA, 0, &"kitchen", -5.0, fx.req("take", "cookie_1")).code)
		. is_equal(HllHouseholdResult.Code.INVALID)
	)
	assert_int(fx.engine.handle(ANA, 0, &"kitchen", INF, fx.req("take", "cookie_1")).code).is_equal(
		HllHouseholdResult.Code.INVALID
	)
	assert_dict(_snapshot(fx)).is_equal(before)


func test_a_clock_that_runs_backwards_or_leaps_is_refused() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(10)
	var before := _snapshot(fx)
	var back := fx.engine.handle(
		ANA, fx.clock.now_msec - 5000, &"kitchen", 1.0, fx.req("take", "cookie_1")
	)
	assert_int(back.code).is_equal(HllHouseholdResult.Code.BAD_CLOCK)
	assert_bool(fx.engine.advance(-1).ok()).is_false()
	var leap := fx.engine.advance(fx.clock.now_msec + 10000000)
	assert_int(leap.code).is_equal(HllHouseholdResult.Code.INVALID)
	assert_dict(_snapshot(fx)).is_equal(before)
	assert_bool(fx.engine.advance(fx.clock.now_msec + 3000).ok()).is_true()


# --- requests: items go through the ledger -------------------------------------------------


func test_taking_an_item_needs_the_right_room_and_reach() -> void:
	var fx := HouseholdFixture.new()
	var far := fx.send(ANA, "take", &"kitchen", "cookie_1", 900.0)
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var other_room := fx.send(ANA, "take", &"nursery", "cookie_1", 10.0)
	assert_int(other_room.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var unknown := fx.send(ANA, "take", &"kitchen", "cookie_99", 10.0)
	assert_int(unknown.code).is_equal(HllHouseholdResult.Code.INVALID)
	assert_str(fx.engine.ledger.spot_of(&"cookie_1")).is_equal("cookie_jar")
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_1", 10.0).ok()).is_true()
	assert_str(fx.engine.ledger.holder_of(&"cookie_1")).is_equal("ana")


func test_two_babies_going_for_one_cookie_are_served_in_order() -> void:
	var fx := HouseholdFixture.new()
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_1").ok()).is_true()
	var late := fx.send(BO, "take", &"kitchen", "cookie_1")
	assert_int(late.code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)
	assert_str(fx.engine.ledger.holder_of(&"cookie_1")).is_equal("ana")
	assert_array(fx.engine.ledger.check_invariants()).is_empty()


func test_hands_hold_two_things() -> void:
	var fx := HouseholdFixture.new()
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_1").ok()).is_true()
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_2").ok()).is_true()
	var third := fx.send(ANA, "take", &"kitchen", "cookie_3")
	assert_int(third.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	assert_str(third.reason).contains("hands are full")


func test_the_bottle_and_the_vase_cannot_be_carried() -> void:
	var fx := HouseholdFixture.new()
	assert_int(fx.send(ANA, "take", &"kitchen", "bottle").code).is_equal(
		HllHouseholdResult.Code.NOT_ALLOWED
	)
	assert_int(fx.send(ANA, "take", &"hall", "vase").code).is_equal(
		HllHouseholdResult.Code.NOT_ALLOWED
	)


func test_eating_needs_a_held_cookie_and_not_other_things() -> void:
	var fx := HouseholdFixture.new()
	var not_held := fx.send(ANA, "eat", &"kitchen", "cookie_1")
	assert_int(not_held.code).is_equal(HllHouseholdResult.Code.NOT_HELD)
	fx.send(ANA, "take", &"nursery", "flashlight")
	var not_food := fx.send(ANA, "eat", &"nursery", "flashlight")
	assert_int(not_food.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	assert_str(fx.engine.ledger.holder_of(&"flashlight")).is_equal("ana")
	assert_int(fx.engine.cookies_eaten).is_equal(0)


func test_you_cannot_eat_or_use_someone_elses_cookie() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "take", &"kitchen", "cookie_1")
	var theft := fx.send(BO, "eat", &"kitchen", "cookie_1")
	assert_int(theft.code).is_equal(HllHouseholdResult.Code.NOT_HELD)
	assert_str(fx.engine.ledger.holder_of(&"cookie_1")).is_equal("ana")
	assert_bool(fx.engine.ledger.is_gone(&"cookie_1")).is_false()


func test_dropping_only_in_allowed_spots_and_rooms() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "take", &"nursery", "flashlight")
	var wrong_spot := fx.send_full(ANA, &"kitchen", fx.req("drop", "flashlight", "cookie_jar"))
	assert_int(wrong_spot.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	var someone_elses_crib := fx.send_full(ANA, &"nursery", fx.req("drop", "flashlight", "crib_bo"))
	assert_int(someone_elses_crib.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	var wrong_room := fx.send_full(ANA, &"kitchen", fx.req("drop", "flashlight", "nursery_floor"))
	assert_int(wrong_room.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var not_held := fx.send_full(ANA, &"nursery", fx.req("drop", "toy_1", "nursery_floor"))
	assert_int(not_held.code).is_equal(HllHouseholdResult.Code.NOT_HELD)
	assert_str(fx.engine.ledger.holder_of(&"flashlight")).is_equal("ana")
	(
		assert_bool(
			fx.send_full(ANA, &"nursery", fx.req("drop", "flashlight", "nursery_floor")).ok()
		)
		. is_true()
	)


func test_the_vase_breaks_once() -> void:
	var fx := HouseholdFixture.new()
	assert_bool(fx.send(ANA, "break_vase", &"hall", "", 20.0).ok()).is_true()
	assert_bool(fx.engine.ledger.is_gone(&"vase")).is_true()
	var again := fx.send(ANA, "break_vase", &"hall", "", 20.0)
	assert_int(again.code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)
	assert_float(fx.engine.suspicion.value).is_less_equal(25.0)


func test_feeding_the_dog_makes_a_friend_who_can_be_petted() -> void:
	var fx := HouseholdFixture.new()
	assert_int(fx.send(ANA, "pet_dog", &"hall", "", 10.0).code).is_equal(
		HllHouseholdResult.Code.NOT_ALLOWED
	)
	var cookie := fx.take_cookie(ANA)
	var far := fx.send_full(ANA, &"hall", fx.req("feed_dog", String(cookie)), 900.0)
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var wrong_room := fx.send_full(ANA, &"kitchen", fx.req("feed_dog", String(cookie)))
	assert_int(wrong_room.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	assert_bool(fx.engine.dog_friend).is_false()
	assert_bool(fx.send_full(ANA, &"hall", fx.req("feed_dog", String(cookie))).ok()).is_true()
	assert_bool(fx.engine.dog_friend).is_true()
	fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_COMFORT] = 0.2
	assert_bool(fx.send(ANA, "pet_dog", &"hall", "", 10.0).ok()).is_true()
	assert_float(fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_COMFORT)).is_equal_approx(
		0.5, 0.001
	)


# --- duplicates and replay --------------------------------------------------------------


func test_a_repeated_request_id_is_answered_once() -> void:
	var fx := HouseholdFixture.new()
	var payload := fx.req("take", "cookie_1")
	var first := fx.send_full(ANA, &"kitchen", payload)
	assert_bool(first.ok()).is_true()
	assert_bool(first.duplicate).is_false()
	var again := fx.send_full(ANA, &"kitchen", payload)
	assert_bool(again.ok()).is_true()
	assert_bool(again.duplicate).is_true()
	assert_int(fx.engine.ledger.held_by(ANA).size()).is_equal(1)


func test_a_repeated_eat_does_not_feed_twice_or_double_the_power() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "take", &"kitchen", "cookie_1")
	fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_HUNGER] = 0.0
	var payload := fx.req("eat", "cookie_1")
	fx.send_full(ANA, &"kitchen", payload)
	var level := fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_HUNGER)
	for i in range(5):
		var replay := fx.send_full(ANA, &"kitchen", payload)
		assert_bool(replay.duplicate).is_true()
	assert_float(fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_HUNGER)).is_equal(level)
	assert_int(fx.engine.cookies_eaten).is_equal(1)
	assert_int(fx.engine.powers.nights_left(ANA, &"sugar_rush")).is_equal(1)


func test_a_duplicate_replays_the_refusal_too() -> void:
	var fx := HouseholdFixture.new()
	var payload := fx.req("take", "cookie_99")
	var first := fx.send_full(ANA, &"kitchen", payload)
	var again := fx.send_full(ANA, &"kitchen", payload)
	assert_int(again.code).is_equal(first.code)
	assert_bool(again.duplicate).is_true()


func test_request_ids_belong_to_one_baby() -> void:
	var fx := HouseholdFixture.new()
	var payload := fx.req("take", "cookie_1")
	assert_bool(fx.send_full(ANA, &"kitchen", payload).ok()).is_true()
	var other := fx.send_full(BO, &"kitchen", payload)
	assert_bool(other.duplicate).is_false()
	assert_int(other.code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)


func test_the_replay_memory_is_bounded() -> void:
	var fx := HouseholdFixture.new()
	var first := fx.req("take", "cookie_1")
	fx.send_full(ANA, &"kitchen", first)
	for i in range(HllHouseholdEngine.RECENT_LIMIT + 5):
		fx.send_full(ANA, &"kitchen", fx.req("take", "cookie_99"))
	# The old answer has aged out, so the request is handled again (and refused: it is held).
	var late := fx.send_full(ANA, &"kitchen", first)
	assert_bool(late.duplicate).is_false()


# --- phases ------------------------------------------------------------------------------


func test_phases_follow_the_machine_edges_and_days_count_up() -> void:
	var fx := HouseholdFixture.new()
	var skip := fx.engine.enter_phase(Phase.Id.NIGHT, 0, 0)
	assert_int(skip.code).is_equal(HllHouseholdResult.Code.WRONG_PHASE)
	var same := fx.engine.enter_phase(Phase.Id.DAY, 1, 0)
	assert_int(same.code).is_equal(HllHouseholdResult.Code.WRONG_PHASE)
	assert_bool(fx.engine.enter_phase(Phase.Id.SUNSET, 0, 0).ok()).is_true()
	var wrong_day := fx.engine.enter_phase(Phase.Id.NIGHT, 5, 0)
	assert_int(wrong_day.code).is_equal(HllHouseholdResult.Code.INVALID)
	assert_bool(fx.engine.enter_phase(Phase.Id.NIGHT, 0, 0).ok()).is_true()
	assert_bool(fx.engine.enter_phase(Phase.Id.DAWN, 0, 0).ok()).is_true()
	assert_bool(fx.engine.enter_phase(Phase.Id.RESULT, 0, 0).ok()).is_true()
	var wrong_next := fx.engine.enter_phase(Phase.Id.DAY, 0, 0)
	assert_int(wrong_next.code).is_equal(HllHouseholdResult.Code.INVALID)
	assert_bool(fx.engine.enter_phase(Phase.Id.DAY, 1, 0).ok()).is_true()
	assert_int(fx.engine.day).is_equal(1)


func test_a_phase_change_cannot_use_a_clock_before_the_last_tick() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(10)
	var early := fx.engine.enter_phase(Phase.Id.SUNSET, 0, fx.clock.now_msec - 3000)
	assert_int(early.code).is_equal(HllHouseholdResult.Code.BAD_CLOCK)
	assert_int(fx.engine.phase).is_equal(Phase.Id.DAY)


func test_the_night_does_not_run_needs_or_routine() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var hunger := fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_HUNGER)
	fx.wait(100)
	assert_float(fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_HUNGER)).is_equal(hunger)
	assert_int(fx.send(ANA, "take", &"nursery", "flashlight").code).is_equal(
		HllHouseholdResult.Code.WRONG_PHASE
	)


func test_a_new_day_restocks_the_jar_and_chest_and_keeps_the_ledger_small() -> void:
	var fx := HouseholdFixture.new()
	for round_number in range(6):
		var cookie := fx.take_cookie(ANA)
		fx.send_full(ANA, &"kitchen", fx.req("eat", String(cookie)))
		fx.idle_cycle()
	assert_int(fx.engine.ledger.items_at(HllHouseItems.SPOT_JAR).size()).is_equal(3)
	assert_int(fx.engine.ledger.items_at(HllHouseItems.SPOT_CHEST).size()).is_equal(2)
	for item in fx.engine.ledger.item_ids():
		assert_bool(fx.engine.ledger.is_gone(item) and item != &"vase").is_false()
	assert_array(fx.engine.check_invariants()).is_empty()


# --- determinism -------------------------------------------------------------------------


func _scripted_day(fx: HouseholdFixture) -> Array[Dictionary]:
	var log: Array[Dictionary] = []
	for step in range(60):
		var events := fx.wait(1).events
		for event in events:
			log.append({"second": fx.engine.second, "event": HllSaveCodec.plain_data(event)})
		if step == 10:
			fx.send(ANA, "take", &"kitchen", "cookie_1")
		if step == 12:
			fx.send_full(ANA, &"kitchen", fx.req("eat", "cookie_1"))
		if step == 20:
			fx.send(BO, "break_vase", &"hall")
	return log


func test_the_same_seed_and_inputs_give_the_same_household() -> void:
	var one := HouseholdFixture.new(77)
	var two := HouseholdFixture.new(77)
	var log_one := _scripted_day(one)
	var log_two := _scripted_day(two)
	assert_array(log_one).is_equal(log_two)
	assert_dict(HllSaveCodec.plain_data(one.engine.to_dict())).is_equal(
		HllSaveCodec.plain_data(two.engine.to_dict())
	)


func test_the_seed_changes_the_cries() -> void:
	var eager := HouseholdFixture.tuning_copy()
	eager.cry_chance_per_second = 0.1
	var seen: Dictionary = {}
	for seed_value in range(12):
		var fx := HouseholdFixture.new(seed_value, [ANA], eager)
		fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_HUNGER] = 0.0
		var first := -1
		for i in range(60):
			if first < 0 and not fx.wait(1).of_type(&"cry").is_empty():
				first = fx.engine.second
		seen[first] = true
	assert_int(seen.size()).is_greater(2)


func test_time_in_one_step_equals_the_same_time_in_many() -> void:
	var one := HouseholdFixture.new(31)
	var many := HouseholdFixture.new(31)
	for fx: HouseholdFixture in [one, many]:
		fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_COMFORT] = 0.1
		fx.send(ANA, "break_vase", &"hall")
	one.wait(70)
	for i in range(70):
		many.wait(1)
	assert_dict(HllSaveCodec.plain_data(one.engine.to_dict())).is_equal(
		HllSaveCodec.plain_data(many.engine.to_dict())
	)


func test_rolls_are_pure_and_spread() -> void:
	assert_float(HllHouseRoll.roll(5, 1, 2, 3)).is_equal(HllHouseRoll.roll(5, 1, 2, 3))
	var low := 0
	var high := 0
	for second in range(2000):
		var value := HllHouseRoll.roll(9, 0, second, 1)
		assert_float(value).is_between(0.0, 0.9999999)
		if value < 0.5:
			low += 1
		else:
			high += 1
	assert_int(low).is_between(850, 1150)
	assert_int(high).is_between(850, 1150)
	assert_float(HllHouseRoll.roll(5, 1, 2, 3)).is_not_equal(HllHouseRoll.roll(6, 1, 2, 3))
	assert_float(HllHouseRoll.roll(5, 1, 2, 3)).is_not_equal(HllHouseRoll.roll(5, 2, 2, 3))
	assert_float(HllHouseRoll.roll(5, 1, 2, 3)).is_not_equal(HllHouseRoll.roll(5, 1, 3, 3))
	assert_float(HllHouseRoll.roll(5, 1, 2, 3)).is_not_equal(HllHouseRoll.roll(5, 1, 2, 4))
	# Extreme inputs stay in range.
	for big in [-9007199254740991, 9007199254740991, 0, -1]:
		var edge := HllHouseRoll.roll(big, big, big, big)
		assert_float(edge).is_between(0.0, 0.9999999)


# --- the older scene facts ---------------------------------------------------------------


func test_mirror_writes_the_facts_the_loop_rules_read() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "take", &"nursery", "flashlight")
	fx.send(ANA, "break_vase", &"hall")
	var cookie := fx.take_cookie(ANA)
	fx.send_full(ANA, &"hall", fx.req("feed_dog", String(cookie)))
	var state := CampaignState.new()
	fx.engine.mirror_to(state)
	assert_bool(state.has_flag(&"has_flashlight")).is_true()
	assert_bool(state.has_flag(&"vase_broken")).is_true()
	assert_bool(state.has_flag(&"dog_friend")).is_true()
	assert_float(float(state.get_q(&"suspicion"))).is_equal(fx.engine.suspicion.value)
