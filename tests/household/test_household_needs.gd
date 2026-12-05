extends GdUnitTestSuite
## Baby needs (issue #24): feeding, rest and comfort are choices with consequences, not
## chores. An adverse state is readable and any one action recovers it.

const ANA: StringName = HouseholdFixture.ANA
const HUNGER: StringName = HllHouseholdTuning.NEED_HUNGER
const REST: StringName = HllHouseholdTuning.NEED_REST
const COMFORT: StringName = HllHouseholdTuning.NEED_COMFORT


func _needs(fx: HouseholdFixture) -> HllBabyNeeds:
	return fx.engine.needs_of(ANA)


func test_needs_drain_slowly_and_report_a_state() -> void:
	var quiet := HouseholdFixture.tuning_copy()
	quiet.cries_per_day_max = 0
	var fx := HouseholdFixture.new(1, [ANA], quiet)
	var needs := _needs(fx)
	assert_float(needs.level(HUNGER)).is_equal_approx(0.8, 0.001)
	assert_str(needs.state_of(HUNGER)).is_equal("good")
	fx.wait(30)
	assert_float(needs.level(HUNGER)).is_less(0.8)
	assert_float(needs.level(HUNGER)).is_greater(0.4)
	fx.wait(60)
	assert_str(needs.state_of(HUNGER)).is_equal("low")


func test_an_unattended_day_has_a_bounded_cost() -> void:
	var fx := HouseholdFixture.new(11)
	var cries: Dictionary = {}
	for i in range(fx.tuning.day_seconds):
		for event in fx.wait(1).of_type(&"cry"):
			cries[event["actor"]] = int(cries.get(event["actor"], 0)) + 1
	for baby: StringName in cries:
		assert_int(cries[baby]).is_less_equal(fx.tuning.cries_per_day_max)
	assert_array(fx.engine.check_invariants()).is_empty()


func test_the_bottle_feeds_and_the_effect_is_readable() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(60)
	var before := _needs(fx).level(HUNGER)
	var answer := fx.send(ANA, "feed", &"kitchen", "", 20.0)
	assert_bool(answer.ok()).is_true()
	assert_float(_needs(fx).level(HUNGER)).is_equal_approx(minf(before + 0.6, 1.0), 0.001)
	var change: Dictionary = answer.of_type(&"need")[0]["change"]
	assert_str(change["need"]).is_equal("hunger")
	assert_float(change["after"]).is_greater(change["before"])


func test_a_full_need_refuses_the_action_so_there_is_nothing_to_spam() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(60)
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_true()
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_false()
	var again := fx.send(ANA, "feed", &"kitchen", "", 20.0)
	assert_int(again.code).is_equal(HllHouseholdResult.Code.NOT_NEEDED)
	assert_str(again.reason).is_not_empty()


func test_the_cooldown_holds_even_when_the_need_is_not_full() -> void:
	var fx := HouseholdFixture.new()
	_needs(fx).levels[HUNGER] = 0.0
	fx.wait(1)
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_true()
	_needs(fx).levels[HUNGER] = 0.1
	var soon := fx.send(ANA, "feed", &"kitchen", "", 20.0)
	assert_int(soon.code).is_equal(HllHouseholdResult.Code.COOLDOWN)
	fx.wait(fx.tuning.action_cooldown_seconds)
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_true()


func test_one_action_per_need_carries_a_whole_day_without_a_cry() -> void:
	var fx := HouseholdFixture.new(5)
	# One bottle, one nap and one hug once each need has dipped, as a player choosing to care would.
	fx.wait(20)
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_true()
	assert_bool(fx.send(ANA, "nap", &"nursery", "", 20.0).ok()).is_true()
	fx.wait(fx.tuning.nap_seconds)
	assert_bool(fx.send(ANA, "take", &"nursery", "blanket_ana", 20.0).ok()).is_true()
	assert_bool(fx.send(ANA, "hug", &"nursery", "", 20.0).ok()).is_true()
	var cries := 0
	for i in range(fx.tuning.day_seconds - 20):
		for event in fx.wait(1).of_type(&"cry"):
			cries += 1 if event["actor"] == ANA else 0
	assert_int(cries).is_equal(0)
	assert_array(_needs(fx).low_needs()).is_empty()


func test_a_nap_makes_the_baby_busy_and_a_nap_pauses_the_drain() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(40)
	assert_bool(fx.send(ANA, "nap", &"nursery", "", 20.0).ok()).is_true()
	var busy := fx.send(ANA, "feed", &"kitchen", "", 20.0)
	assert_int(busy.code).is_equal(HllHouseholdResult.Code.BUSY)
	var hunger := _needs(fx).level(HUNGER)
	fx.wait(fx.tuning.nap_seconds - 1)
	assert_float(_needs(fx).level(HUNGER)).is_equal_approx(hunger, 0.001)
	fx.wait(5)
	assert_bool(_needs(fx).is_napping(fx.engine.second)).is_false()


func test_naps_happen_in_the_crib_only() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(40)
	var far := fx.send(ANA, "nap", &"nursery", "", 500.0)
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var wrong_room := fx.send(ANA, "nap", &"kitchen", "", 10.0)
	assert_int(wrong_room.code).is_equal(HllHouseholdResult.Code.TOO_FAR)


func test_a_low_need_is_labelled_with_its_cost_and_a_hint() -> void:
	var fx := HouseholdFixture.new()
	_needs(fx).levels[HUNGER] = 0.1
	var rows := fx.engine.needs_report(ANA)
	var hunger: Dictionary = rows[0]
	assert_bool(hunger["adverse"]).is_true()
	assert_str(hunger["label"]).is_equal("Hungry")
	assert_str(hunger["effect"]).contains("4 less max hp")
	assert_str(hunger["hint"]).contains("bottle")
	var rest: Dictionary = rows[1]
	assert_bool(rest["adverse"]).is_false()
	assert_str(rest["state"]).is_equal("good")
	assert_str(rest["label"]).is_equal("Rested")


func test_an_ok_need_shows_no_label_and_a_good_need_no_hint() -> void:
	var fx := HouseholdFixture.new()
	_needs(fx).levels[COMFORT] = 0.45
	var rows := fx.engine.needs_report(ANA)
	assert_str(rows[2]["label"]).is_equal("")
	assert_str(rows[2]["hint"]).is_not_empty()
	assert_str(rows[0]["hint"]).is_equal("")


func test_recovery_leaves_the_adverse_state() -> void:
	var fx := HouseholdFixture.new()
	_needs(fx).levels[HUNGER] = 0.0
	fx.wait(1)
	var answer := fx.send(ANA, "feed", &"kitchen", "", 20.0)
	var change: Dictionary = answer.of_type(&"need")[0]["change"]
	assert_str(change["from_state"]).is_equal("low")
	assert_str(change["to_state"]).is_not_equal("low")
	assert_bool(fx.engine.needs_report(ANA)[0]["adverse"]).is_false()


func test_a_cry_a_parent_hears_is_answered_with_comfort() -> void:
	# From second 30 the parent tidies the hall, one room from the nursery, so a cry is heard.
	var fx := HouseholdFixture.new(8)
	fx.wait(31)
	_needs(fx).levels[COMFORT] = 0.0
	var soothed := false
	for i in range(19):
		var step := fx.wait(1)
		if not step.of_type(&"soothed").is_empty():
			soothed = true
			break
	assert_bool(soothed).is_true()
	assert_float(_needs(fx).level(COMFORT)).is_greater(0.3)


func test_hunger_changes_the_nights_battle_preparation() -> void:
	var fx := HouseholdFixture.new()
	var seat := HllBattleParticipant.make(ANA, "Ana", 60, [&"binky_blast"] as Array[StringName])
	var moves := HllBattleData.all_moves()
	var fed := fx.engine.battle_participant(seat, moves)
	assert_int(fed.max_hp).is_equal(66)
	_needs(fx).levels[HUNGER] = 0.1
	var hungry := fx.engine.battle_participant(seat, moves)
	assert_int(hungry.max_hp).is_equal(56)
	_needs(fx).levels[HUNGER] = 0.5
	assert_int(fx.engine.battle_participant(seat, moves).max_hp).is_equal(60)


func test_rest_changes_how_loud_the_baby_is() -> void:
	var fx := HouseholdFixture.new()
	assert_float(_needs(fx).noise_mult()).is_equal(0.75)
	_needs(fx).levels[REST] = 0.1
	assert_float(_needs(fx).noise_mult()).is_equal(1.3)
	_needs(fx).levels[REST] = 0.45
	assert_float(_needs(fx).noise_mult()).is_equal(1.0)


func test_a_cookie_feeds_but_is_scarce() -> void:
	var fx := HouseholdFixture.new()
	_needs(fx).levels[HUNGER] = 0.2
	fx.wait(1)
	var cookie := fx.take_cookie(ANA)
	var eaten := fx.send_full(ANA, &"kitchen", fx.req("eat", String(cookie)))
	assert_bool(eaten.ok()).is_true()
	assert_float(_needs(fx).level(HUNGER)).is_greater(0.5)
	assert_int(fx.engine.cookies_eaten).is_equal(1)
	assert_int(fx.engine.ledger.items_at(HllHouseItems.SPOT_JAR).size()).is_equal(2)
	assert_bool(fx.engine.ledger.is_gone(cookie)).is_true()


func test_needs_start_the_day_where_the_tuning_says_and_reset_each_day() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(80)
	assert_str(_needs(fx).state_of(REST)).is_equal("low")
	fx.idle_cycle()
	assert_float(_needs(fx).level(HUNGER)).is_equal_approx(0.8, 0.001)
	assert_int(_needs(fx).cries_today).is_equal(0)


func test_the_cry_is_a_pure_function_of_the_inputs() -> void:
	var a := HllBabyNeeds.new(HllHouseholdTuning.load_default())
	var b := HllBabyNeeds.new(HllHouseholdTuning.load_default())
	a.levels[HUNGER] = 0.0
	b.levels[HUNGER] = 0.0
	assert_bool(a.cry_now(0.0, 100)).is_true()
	assert_bool(b.cry_now(0.0, 100)).is_true()
	# The cooldown blocks an immediate second cry whatever the roll.
	assert_bool(a.cry_now(0.0, 101)).is_false()
	# A roll at or above the chance never cries.
	assert_bool(b.cry_now(0.99, 200)).is_false()
	# No low need, no cry.
	var calm := HllBabyNeeds.new(HllHouseholdTuning.load_default())
	assert_bool(calm.cry_now(0.0, 100)).is_false()
