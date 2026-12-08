# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The cooperative crib escape and the dawn return (issue #26): hiding, distraction,
## teammate help, detected and undetected returns with different next-day consequences.

const ANA: StringName = HouseholdFixture.ANA
const BO: StringName = HouseholdFixture.BO


func _watchful(fx: HouseholdFixture) -> void:
	fx.engine.suspicion.add_amount(&"seen_mischief", 30.0, 0, 0)


func _climb(fx: HouseholdFixture, actor: StringName, steps: int) -> void:
	for i in range(steps):
		var answer := fx.send(actor, "climb", &"nursery")
		assert_bool(answer.ok()).is_true()
		fx.wait(1)


func _climb_out(fx: HouseholdFixture, actor: StringName) -> void:
	_climb(fx, actor, fx.tuning.climb_steps)
	assert_int(fx.engine.escape.stage_of(actor)).is_equal(HllEscape.Stage.FLOOR)
	fx.engine.report_room(actor, &"hall")
	assert_int(fx.engine.escape.stage_of(actor)).is_equal(HllEscape.Stage.OUT)


func _to_dawn(fx: HouseholdFixture) -> void:
	fx.go(Phase.Id.NIGHT)
	fx.go(Phase.Id.DAWN)


# --- sunset: climbing, hiding, checks ---------------------------------------------------


func test_a_calm_house_lets_a_baby_climb_out_unnoticed() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	assert_float(fx.engine.suspicion.value).is_equal(0.0)
	assert_int(fx.engine.supervision()["check_interval"]).is_equal(0)


func test_climbing_takes_steps_and_one_step_per_second() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	assert_bool(fx.send(ANA, "climb", &"nursery").ok()).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.CLIMBING)
	var too_soon := fx.send(ANA, "climb", &"nursery")
	assert_int(too_soon.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	fx.wait(1)
	fx.send(ANA, "climb", &"nursery")
	fx.wait(1)
	fx.send(ANA, "climb", &"nursery")
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.FLOOR)
	fx.wait(1)
	assert_bool(fx.send(ANA, "climb", &"nursery").ok()).is_false()


func test_a_watchful_parent_catches_a_baby_on_the_floor() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	assert_int(fx.engine.supervision()["check_interval"]).is_equal(30)
	_climb(fx, ANA, 3)
	var caught := false
	for i in range(20):
		var step := fx.wait(1)
		for event in step.of_type(&"stage"):
			if event["kind"] == &"seen_escaping":
				caught = true
	assert_bool(caught).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.IN_CRIB)
	var reasons := " ".join(fx.engine.explain())
	assert_str(reasons).contains("caught the baby out of the crib")


func test_hiding_in_the_toy_chest_avoids_being_seen_but_the_empty_crib_is_noticed() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	_climb(fx, ANA, 3)
	var hide := fx.send(ANA, "hide", &"nursery", "", 20.0)
	assert_bool(hide.ok()).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HIDING)
	var alarmed := false
	for i in range(20):
		for event in fx.wait(1).of_type(&"stage"):
			assert_str(event["kind"]).is_not_equal("seen_escaping")
			if event["kind"] == &"empty_crib":
				alarmed = true
	assert_bool(alarmed).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HIDING)
	assert_array(fx.engine.escape.alarmed).contains([ANA])


func test_a_blanket_in_the_crib_fools_the_check() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	assert_bool(fx.send(ANA, "take", &"nursery", "blanket_ana").ok()).is_true()
	var payload := fx.req("drop", "blanket_ana", "crib_ana")
	assert_bool(fx.send_full(ANA, &"nursery", payload).ok()).is_true()
	fx.wait(1)
	_climb_out(fx, ANA)
	var fooled := false
	for i in range(20):
		for event in fx.wait(1).of_type(&"stage"):
			assert_str(event["kind"]).is_not_equal("empty_crib")
			if event["kind"] == &"fooled":
				fooled = true
	assert_bool(fooled).is_true()
	assert_array(fx.engine.escape.alarmed).is_empty()


func test_an_empty_crib_with_no_decoy_alarms_the_parent() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	var before := fx.engine.suspicion.value
	for i in range(20):
		fx.wait(1)
	assert_float(fx.engine.suspicion.value).is_greater(before - 0.5)
	assert_array(fx.engine.escape.alarmed).contains([ANA])
	var causes: Array[String] = []
	for entry in fx.engine.suspicion.log:
		causes.append(String(entry["cause"]))
	assert_array(causes).contains(["empty_crib"])


# --- cooperation -----------------------------------------------------------------------


func test_a_free_teammate_helps_a_baby_still_in_the_crib() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, BO)
	fx.engine.report_room(BO, &"nursery")
	assert_bool(fx.engine.escape.is_free(BO)).is_true()
	var payload := fx.req("assist", "", "", "ana")
	var helped := fx.send_full(BO, &"nursery", payload, 30.0)
	assert_bool(helped.ok()).is_true()
	assert_int(fx.engine.escape.steps[ANA]).is_equal(1)
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.CLIMBING)
	# The helper needs a moment to catch their breath.
	var soon := fx.send_full(BO, &"nursery", fx.req("assist", "", "", "ana"), 30.0)
	assert_str(soon.reason).contains("breath")
	fx.wait(fx.tuning.assist_cooldown_seconds)
	assert_bool(fx.send_full(BO, &"nursery", fx.req("assist", "", "", "ana"), 30.0).ok()).is_true()
	fx.wait(fx.tuning.assist_cooldown_seconds)
	fx.send_full(BO, &"nursery", fx.req("assist", "", "", "ana"), 30.0)
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.FLOOR)


func test_help_is_refused_for_babies_who_cannot_give_or_take_it() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	var in_crib_helper := fx.send_full(BO, &"nursery", fx.req("assist", "", "", "ana"), 30.0)
	assert_str(in_crib_helper.reason).contains("out of the crib")
	_climb_out(fx, BO)
	fx.engine.report_room(BO, &"nursery")
	var far := fx.send_full(BO, &"nursery", fx.req("assist", "", "", "ana"), 900.0)
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var self_help := fx.send_full(BO, &"nursery", fx.req("assist", "", "", "bo"), 30.0)
	assert_bool(self_help.ok()).is_false()
	var stranger := fx.send_full(BO, &"nursery", fx.req("assist", "", "", "nobody"), 30.0)
	assert_int(stranger.code).is_equal(HllHouseholdResult.Code.UNKNOWN_ACTOR)
	assert_int(fx.engine.escape.steps[ANA]).is_equal(0)


func test_a_thrown_toy_draws_the_parent_away_and_delays_the_check() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	_climb(fx, ANA, 3)
	fx.wait(7)
	assert_bool(fx.send(BO, "take", &"nursery", "toy_1", 10.0).ok()).is_true()
	# The check is due at second 14. The toy lands in the kitchen at 10.
	var thrown := fx.send_full(BO, &"kitchen", fx.req("distract", "toy_1"))
	assert_bool(thrown.ok()).is_true()
	assert_bool(fx.engine.parent.investigating(fx.engine.second)).is_true()
	var checked_at := -1
	for i in range(14):
		var step := fx.wait(1)
		if checked_at < 0 and not step.of_type(&"check").is_empty():
			checked_at = fx.engine.second
	assert_int(checked_at).is_greater(14)
	assert_bool(fx.engine.ledger.is_gone(&"toy_1")).is_true()


func test_a_distraction_costs_a_little_suspicion_and_a_toy() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	fx.send(BO, "take", &"nursery", "toy_1", 10.0)
	var before := fx.engine.suspicion.value
	var thrown := fx.send_full(BO, &"kitchen", fx.req("distract", "toy_1"))
	assert_bool(thrown.ok()).is_true()
	assert_float(fx.engine.suspicion.value).is_equal(before + 3.0)
	var again := fx.send_full(BO, &"kitchen", fx.req("distract", "toy_1"))
	assert_bool(again.ok()).is_false()


# --- dawn return -----------------------------------------------------------------------


func test_an_early_unseen_return_is_clean() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.RETURNING)
	fx.wait(5)
	fx.engine.report_room(ANA, &"nursery")
	var home := fx.send(ANA, "return_home", &"nursery", "", 20.0)
	assert_bool(home.ok()).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HOME_CLEAN)
	assert_str(home.of_type(&"dawn_result")[0]["result"]["result"]).is_equal("clean")


func test_a_late_return_after_the_parent_wakes_is_detected() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	fx.wait(fx.tuning.wake_seconds + 2)
	assert_bool(fx.engine.escape.wake_done).is_true()
	var home := fx.send(ANA, "return_home", &"nursery", "", 20.0)
	assert_bool(home.ok()).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HOME_DETECTED)
	assert_str(home.of_type(&"dawn_result")[0]["result"]["why"]).contains("after the parent woke")


func test_an_alarmed_baby_is_detected_even_when_it_returns_early() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	fx.wait(20)
	assert_array(fx.engine.escape.alarmed).contains([ANA])
	_to_dawn(fx)
	# The alarm also brings the wake-up forward.
	assert_int(fx.engine.escape.wake_second).is_equal(
		fx.tuning.wake_seconds - fx.tuning.alarm_wake_penalty_seconds
	)
	fx.wait(2)
	var home := fx.send(ANA, "return_home", &"nursery", "", 20.0)
	assert_str(home.of_type(&"dawn_result")[0]["result"]["why"]).contains("already found")
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HOME_DETECTED)


func test_a_baby_that_never_comes_home_is_found_when_the_morning_runs_out() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	var last := fx.wait(fx.tuning.dawn_seconds)
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HOME_DETECTED)
	assert_str(last.of_type(&"dawn_result")[0]["result"]["result"]).is_equal("late")
	assert_bool(fx.engine.dawn_finished).is_true()


func test_the_return_is_playable_whether_the_night_was_won_or_lost() -> void:
	for outcome: StringName in [&"won", &"lost"]:
		var fx := HouseholdFixture.new()
		fx.go(Phase.Id.SUNSET)
		_climb_out(fx, ANA)
		fx.go(Phase.Id.NIGHT)
		var dawn := fx.engine.enter_phase(Phase.Id.DAWN, 0, fx.clock.now_msec)
		assert_bool(dawn.ok()).is_true()
		fx.engine.record_night_outcome(outcome)
		fx.wait(3)
		var home := fx.send(ANA, "return_home", &"nursery", "", 20.0)
		assert_bool(home.ok()).is_true()
		assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.HOME_CLEAN)
		assert_str(String(fx.engine.night_outcome)).is_equal(String(outcome))


func test_returning_needs_the_crib_and_a_baby_that_is_out() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	var far := fx.send(ANA, "return_home", &"nursery", "", 900.0)
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var wrong_room := fx.send(ANA, "return_home", &"kitchen", "", 10.0)
	assert_int(wrong_room.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	var stayed := fx.send(BO, "return_home", &"nursery", "", 10.0)
	assert_int(stayed.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.RETURNING)


func test_the_wrong_phase_refuses_escape_verbs() -> void:
	var fx := HouseholdFixture.new()
	var day := fx.send(ANA, "climb", &"nursery")
	assert_int(day.code).is_equal(HllHouseholdResult.Code.WRONG_PHASE)
	fx.go(Phase.Id.SUNSET)
	assert_int(fx.send(ANA, "break_vase", &"hall").code).is_equal(
		HllHouseholdResult.Code.WRONG_PHASE
	)
	assert_int(fx.send(ANA, "return_home", &"nursery").code).is_equal(
		HllHouseholdResult.Code.WRONG_PHASE
	)


# --- next-day consequences -------------------------------------------------------------


func _finish_night_and_start_day(fx: HouseholdFixture) -> void:
	fx.wait(fx.tuning.dawn_seconds)
	fx.go(Phase.Id.RESULT)
	fx.go(Phase.Id.DAY)


func test_a_clean_return_makes_a_calmer_better_rested_next_day() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	assert_bool(fx.send(ANA, "take", &"nursery", "blanket_ana").ok()).is_true()
	fx.send_full(ANA, &"nursery", fx.req("drop", "blanket_ana", "crib_ana"))
	fx.wait(1)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	fx.wait(2)
	assert_bool(fx.send(ANA, "return_home", &"nursery", "", 20.0).ok()).is_true()
	var before := fx.engine.suspicion.value
	_finish_night_and_start_day(fx)
	assert_str(fx.engine.next_day["kind"]).is_equal("clean")
	assert_float(fx.engine.suspicion.value).is_less(before)
	assert_float(fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_REST)).is_equal_approx(
		0.95, 0.001
	)
	assert_bool(fx.engine.supervision()["close_watch"]).is_false()
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_1", 10.0).ok()).is_true()


func test_a_detected_return_brings_a_closer_watch_a_locked_jar_and_a_rough_start() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	_to_dawn(fx)
	fx.wait(fx.tuning.wake_seconds + 2)
	fx.send(ANA, "return_home", &"nursery", "", 20.0)
	_finish_night_and_start_day(fx)
	assert_str(fx.engine.next_day["kind"]).is_equal("detected")
	assert_float(fx.engine.suspicion.value).is_greater(0.0)
	var info := fx.engine.supervision()
	assert_bool(info["close_watch"]).is_true()
	assert_int(info["tier"]).is_greater(fx.engine.suspicion.tier())
	assert_float(fx.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_REST)).is_equal_approx(
		0.35, 0.001
	)
	var locked := fx.send(ANA, "take", &"kitchen", "cookie_1", 10.0)
	assert_int(locked.code).is_equal(HllHouseholdResult.Code.LOCKED)
	assert_str(locked.reason).contains("high shelf")
	assert_str(" ".join(fx.engine.explain())).contains("Caught coming back")
	# The watch and the lock both end.
	fx.wait(fx.tuning.detected_watch_seconds)
	assert_bool(fx.send(ANA, "take", &"kitchen", "cookie_1", 10.0).ok()).is_true()
	assert_bool(fx.engine.supervision()["close_watch"]).is_false()


func test_clean_and_detected_days_differ_in_every_way_they_should() -> void:
	var clean := HouseholdFixture.new(4)
	var caught := HouseholdFixture.new(4)
	for fx: HouseholdFixture in [clean, caught]:
		fx.go(Phase.Id.SUNSET)
		_climb_out(fx, ANA)
		_to_dawn(fx)
	clean.wait(2)
	clean.send(ANA, "return_home", &"nursery", "", 20.0)
	caught.wait(caught.tuning.wake_seconds + 2)
	caught.send(ANA, "return_home", &"nursery", "", 20.0)
	_finish_night_and_start_day(clean)
	_finish_night_and_start_day(caught)
	assert_float(caught.engine.suspicion.value).is_greater(clean.engine.suspicion.value)
	assert_int(caught.engine.tier()).is_greater_equal(clean.engine.tier())
	assert_float(caught.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_REST)).is_less(
		clean.engine.needs_of(ANA).level(HllHouseholdTuning.NEED_REST)
	)


func test_nobody_leaving_the_crib_has_a_neutral_morning() -> void:
	var fx := HouseholdFixture.new()
	fx.go(Phase.Id.SUNSET)
	_to_dawn(fx)
	_finish_night_and_start_day(fx)
	assert_str(fx.engine.next_day["kind"]).is_equal("stayed")
	assert_bool(fx.engine.supervision()["close_watch"]).is_false()


func test_caught_in_bed_returns_everyone_to_the_crib() -> void:
	var fx := HouseholdFixture.new()
	_watchful(fx)
	fx.go(Phase.Id.SUNSET)
	_climb_out(fx, ANA)
	var dawn := fx.go(Phase.Id.DAWN)
	assert_bool(dawn.ok()).is_true()
	assert_int(fx.engine.escape.stage_of(ANA)).is_equal(HllEscape.Stage.IN_CRIB)
	assert_bool(fx.engine.dawn_finished).is_true()
