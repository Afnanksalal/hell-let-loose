extends GdUnitTestSuite
## Suspicion and parent routines (issue #25): every change has a cause, a size and a reason
## the player can read; it recovers, and it carries from daytime into sunset.

const ANA: StringName = HouseholdFixture.ANA


func test_a_crash_raises_suspicion_with_a_readable_reason() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	# The parent starts in the kitchen; the hall is one room away, so a crash is heard.
	var answer := fx.send(ANA, "break_vase", &"hall", "", 10.0)
	assert_bool(answer.ok()).is_true()
	assert_float(fx.engine.suspicion.value).is_equal(25.0)
	var entry: Dictionary = answer.of_type(&"suspicion")[0]["entry"]
	assert_str(entry["cause"]).is_equal("noise_crash")
	assert_str(entry["reason"]).contains("+25")
	assert_str(entry["reason"]).contains("vase")


func test_a_noise_nobody_hears_costs_nothing_and_says_so() -> void:
	# The parent cooks in the kitchen for the first 30 seconds, two rooms from the nursery,
	# so a quiet cry is not heard.
	var eager := HouseholdFixture.tuning_copy()
	eager.cry_chance_per_second = 1.0
	var fx := HouseholdFixture.new(3, [ANA], eager)
	fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_HUNGER] = 0.0
	var cry_seen := false
	for i in range(30):
		var step := fx.wait(1)
		for noise in step.of_type(&"noise"):
			cry_seen = true
			assert_bool(noise["heard"]).is_false()
	assert_bool(cry_seen).is_true()
	assert_float(fx.engine.suspicion.value).is_equal(0.0)


func test_a_loud_noise_two_rooms_away_is_heard_but_a_quiet_one_is_not() -> void:
	var routine := HllParentRoutine.new(HllHouseholdTuning.load_default())
	# Second 0 of the day: the parent is cooking in the kitchen. Nursery is two rooms away.
	assert_bool(routine.hears(&"nursery", 0.5, Phase.Id.DAY, 0, 0)).is_false()
	assert_bool(routine.hears(&"nursery", 0.9, Phase.Id.DAY, 0, 0)).is_true()
	assert_bool(routine.hears(&"hall", 0.5, Phase.Id.DAY, 0, 0)).is_true()
	assert_bool(routine.hears(&"hall", 0.0, Phase.Id.DAY, 0, 0)).is_false()
	assert_bool(routine.hears(&"hall", NAN, Phase.Id.DAY, 0, 0)).is_false()


func test_rooms_are_counted_in_hops() -> void:
	assert_int(HllParentRoutine.hops(&"nursery", &"nursery")).is_equal(0)
	assert_int(HllParentRoutine.hops(&"nursery", &"hall")).is_equal(1)
	assert_int(HllParentRoutine.hops(&"nursery", &"kitchen")).is_equal(2)
	assert_int(HllParentRoutine.hops(&"nursery", &"bedroom")).is_equal(2)
	assert_int(HllParentRoutine.hops(&"nursery", &"attic")).is_equal(-1)


func test_the_parent_follows_the_routine_and_wraps() -> void:
	var routine := HllParentRoutine.new(HllHouseholdTuning.load_default())
	assert_str(routine.room_at(Phase.Id.DAY, 0, 0)).is_equal("kitchen")
	assert_str(routine.room_at(Phase.Id.DAY, 35, 0)).is_equal("hall")
	assert_str(routine.room_at(Phase.Id.DAY, 55, 0)).is_equal("nursery")
	assert_str(routine.room_at(Phase.Id.DAY, 95, 0)).is_equal("kitchen")
	assert_str(routine.activity_at(Phase.Id.DAY, 55, 0)).is_equal("Checking the nursery")


func test_a_heard_noise_sends_the_parent_to_investigate_then_back() -> void:
	var routine := HllParentRoutine.new(HllHouseholdTuning.load_default())
	var heard := routine.on_noise(&"hall", 0.75, Phase.Id.DAY, 10, 0)
	assert_bool(heard["heard"]).is_true()
	assert_str(routine.room_at(Phase.Id.DAY, 12, 0)).is_equal("hall")
	assert_str(routine.activity_at(Phase.Id.DAY, 12, 0)).is_equal("Checking out a noise")
	assert_str(routine.room_at(Phase.Id.DAY, 18, 0)).is_equal("kitchen")


func test_a_missing_cookie_is_noticed_once_in_its_room() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	var cookie := fx.take_cookie(ANA)
	assert_str(cookie).is_not_equal("")
	# The parent cooks in the kitchen for 30 seconds, so the jar is checked at once.
	var raised := 0
	for i in range(40):
		var step := fx.wait(1)
		raised += step.of_type(&"noticed").size()
	assert_int(raised).is_equal(1)
	var causes: Array[String] = []
	for entry in fx.engine.suspicion.log:
		causes.append(String(entry["cause"]))
	assert_array(causes).contains(["missing_item"])


func test_putting_back_what_was_noticed_recovers_suspicion() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	var flashlight := "flashlight"
	assert_bool(fx.send(ANA, "take", &"nursery", flashlight).ok()).is_true()
	# The parent checks the nursery from second 50.
	fx.wait(55)
	assert_array(fx.engine.parent.noticed).contains([&"flashlight"])
	var before := fx.engine.suspicion.value
	var payload := fx.req("drop", "flashlight", "nursery_shelf")
	var answer := fx.send_full(ANA, &"nursery", payload)
	assert_bool(answer.ok()).is_true()
	assert_float(fx.engine.suspicion.value).is_less(before)
	assert_array(fx.engine.parent.noticed).is_empty()
	var entry: Dictionary = answer.of_type(&"suspicion")[0]["entry"]
	assert_str(entry["cause"]).is_equal("put_back")


func test_putting_back_something_nobody_missed_gives_no_credit() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	assert_bool(fx.send(ANA, "take", &"nursery", "flashlight").ok()).is_true()
	var payload := fx.req("drop", "flashlight", "nursery_shelf")
	var answer := fx.send_full(ANA, &"nursery", payload)
	assert_bool(answer.ok()).is_true()
	assert_array(answer.of_type(&"suspicion")).is_empty()
	assert_float(fx.engine.suspicion.value).is_equal(0.0)


func test_suspicion_decays_after_a_calm_spell_and_never_below_zero() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	fx.send(ANA, "break_vase", &"hall", "")
	var raised := fx.engine.suspicion.value
	fx.wait(4)
	assert_float(fx.engine.suspicion.value).is_equal(raised)
	fx.wait(20)
	assert_float(fx.engine.suspicion.value).is_less(raised)
	fx.wait(200)
	assert_float(fx.engine.suspicion.value).is_equal(0.0)
	var causes: Array[String] = []
	for entry in fx.engine.suspicion.log:
		causes.append(String(entry["cause"]))
	assert_array(causes).contains(["calm_decay"])


func test_a_nap_relaxes_the_house_once_the_baby_is_sleepy() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "break_vase", &"hall", "")
	fx.wait(70)
	var before := fx.engine.suspicion.value
	assert_bool(fx.send(ANA, "nap", &"nursery", "", 20.0).ok()).is_true()
	assert_float(fx.engine.suspicion.value).is_less(before)


func test_tier_changes_are_announced_with_the_reason() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	var answer := fx.send(ANA, "break_vase", &"hall", "")
	var tiers := answer.of_type(&"tier")
	assert_int(tiers.size()).is_equal(1)
	assert_int(tiers[0]["from"]).is_equal(0)
	assert_int(tiers[0]["to"]).is_equal(1)
	assert_str(tiers[0]["reason"]).is_not_empty()


func test_daytime_suspicion_is_still_there_at_sunset_and_explained() -> void:
	var fx := HouseholdFixture.new()
	fx.wait(1)
	fx.send(ANA, "break_vase", &"hall", "")
	fx.wait(80)
	var carried := fx.engine.suspicion.value
	assert_float(carried).is_greater(0.0)
	fx.go(Phase.Id.SUNSET)
	assert_float(fx.engine.suspicion.value).is_equal(carried)
	var lines := fx.engine.explain()
	assert_str(" ".join(lines)).contains("vase")
	assert_int(fx.engine.supervision()["tier"]).is_equal(fx.tuning.tier_of(carried))


func test_a_new_day_keeps_half_of_the_worry_and_says_why() -> void:
	var fx := HouseholdFixture.new()
	fx.send(ANA, "break_vase", &"hall", "")
	var before := fx.engine.suspicion.value
	fx.idle_cycle()
	var after := fx.engine.suspicion.value
	assert_float(after).is_less(before)
	var last: Dictionary = fx.engine.suspicion.log[fx.engine.suspicion.log.size() - 1]
	var causes: Array[String] = []
	for entry in fx.engine.suspicion.log:
		causes.append(String(entry["cause"]))
	assert_array(causes).contains(["day_carry"])
	assert_bool(last.has("reason")).is_true()


func test_sunset_supervision_depends_on_the_tier() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	var calm := fx.engine.supervision()
	assert_str(calm["parent_room"]).is_equal("bedroom")
	assert_int(calm["check_interval"]).is_equal(0)
	assert_bool(calm["monitor"]).is_false()
	fx.engine.suspicion.add_amount(&"seen_mischief", 60.0, 0, 1)
	var alert := fx.engine.supervision()
	assert_int(alert["tier"]).is_equal(2)
	assert_bool(alert["monitor"]).is_true()
	assert_str(alert["parent_room"]).is_equal("hall")
	assert_float(alert["parent_speed"]).is_greater(calm["parent_speed"])


func test_the_monitor_hears_a_quiet_nursery_noise_from_anywhere() -> void:
	var routine := HllParentRoutine.new(HllHouseholdTuning.load_default())
	# Tier 2 is alert: monitor on, so even a quiet noise in the nursery is heard from the bedroom.
	assert_bool(routine.hears(&"nursery", 0.3, Phase.Id.SUNSET, 5, 2)).is_true()
	# Tier 0 sleeps in the bedroom, two rooms away: a quiet noise is not heard.
	assert_bool(routine.hears(&"nursery", 0.3, Phase.Id.SUNSET, 5, 0)).is_false()
	assert_bool(routine.hears(&"nursery", 0.8, Phase.Id.SUNSET, 5, 0)).is_true()


func test_suspicion_log_is_bounded() -> void:
	var tuning := HllHouseholdTuning.load_default()
	var sus := HllSuspicion.new(tuning)
	for i in range(HllSuspicion.LOG_LIMIT * 3):
		sus.add(&"noise_toy", 0, 0)
	assert_int(sus.log.size()).is_equal(HllSuspicion.LOG_LIMIT)
	assert_float(sus.value).is_less_equal(tuning.suspicion_max)


func test_suspicion_never_leaves_its_range() -> void:
	var tuning := HllHouseholdTuning.load_default()
	var sus := HllSuspicion.new(tuning)
	for i in range(50):
		sus.add(&"empty_crib", 0, 0)
	assert_float(sus.value).is_equal(tuning.suspicion_max)
	for i in range(50):
		sus.add(&"clean_return", 0, 0)
	assert_float(sus.value).is_equal(0.0)
	# A change that cannot move the value is still logged, with a delta of zero.
	assert_float(sus.log[sus.log.size() - 1]["delta"]).is_equal(0.0)


func test_report_seen_is_a_host_call_and_needs_a_watching_phase() -> void:
	var fx := HouseholdFixture.new()
	var seen := fx.engine.report_seen(ANA)
	assert_bool(seen.ok()).is_true()
	assert_float(fx.engine.suspicion.value).is_equal(15.0)
	assert_bool(fx.engine.report_seen(&"nobody").ok()).is_false()
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	assert_bool(fx.engine.report_seen(ANA).ok()).is_false()
