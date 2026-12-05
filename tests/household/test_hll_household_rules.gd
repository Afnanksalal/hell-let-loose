extends GdUnitTestSuite
## Household rules: interaction effects, suspicion, being caught, parent vision.

var state: CampaignState


func before_test() -> void:
	state = CampaignState.new()


# --- interactions ---------------------------------------------------------


func test_flashlight_sets_quality_once() -> void:
	var first: Dictionary = HllHouseholdRules.apply_interaction(&"flashlight", state)
	assert_bool(first["ok"]).is_true()
	assert_bool(state.has_flag(&"has_flashlight")).is_true()
	var again: Dictionary = HllHouseholdRules.apply_interaction(&"flashlight", state)
	assert_bool(again["ok"]).is_false()


func test_vase_breaks_adds_suspicion_and_alarms() -> void:
	var res: Dictionary = HllHouseholdRules.apply_interaction(&"vase", state)
	assert_bool(res["ok"]).is_true()
	assert_bool(res["alarm"]).is_true()
	assert_bool(state.has_flag(&"vase_broken")).is_true()
	assert_float(state.get_q(&"suspicion")).is_equal(25.0)
	var again: Dictionary = HllHouseholdRules.apply_interaction(&"vase", state)
	assert_bool(again["ok"]).is_false()
	assert_float(state.get_q(&"suspicion")).is_equal(25.0)


func test_cookie_jar_counts_and_gives_rush() -> void:
	var res: Dictionary = HllHouseholdRules.apply_interaction(&"cookie_jar", state)
	HllHouseholdRules.apply_interaction(&"cookie_jar", state)
	assert_bool(res["rush"]).is_true()
	assert_int(state.get_q(&"cookies_eaten")).is_equal(2)


func test_dog_needs_a_cookie() -> void:
	var empty: Dictionary = HllHouseholdRules.apply_interaction(&"dog", state)
	assert_bool(empty["ok"]).is_false()
	assert_bool(state.has_flag(&"dog_friend")).is_false()
	HllHouseholdRules.apply_interaction(&"cookie_jar", state)
	var fed: Dictionary = HllHouseholdRules.apply_interaction(&"dog", state)
	assert_bool(fed["ok"]).is_true()
	assert_bool(state.has_flag(&"dog_friend")).is_true()
	assert_bool(state.has_flag(&"cookie_pocket")).is_false()


# --- suspicion ------------------------------------------------------------


func test_suspicion_clamps_to_range() -> void:
	HllHouseholdRules.add_suspicion(state, 80.0)
	assert_float(HllHouseholdRules.add_suspicion(state, 80.0)).is_equal(100.0)
	assert_float(HllHouseholdRules.add_suspicion(state, -500.0)).is_equal(0.0)


func test_suspicion_decays_to_zero() -> void:
	assert_float(HllHouseholdRules.decay_suspicion(10.0, 1.0)).is_less(10.0)
	assert_float(HllHouseholdRules.decay_suspicion(0.1, 10.0)).is_equal(0.0)


func test_bedtime_parent_speeds_up_with_suspicion() -> void:
	assert_float(HllHouseholdRules.bedtime_parent_speed_mult(0.0)).is_equal(1.0)
	var high: float = HllHouseholdRules.bedtime_parent_speed_mult(100.0)
	assert_float(high).is_greater(1.5)
	assert_float(HllHouseholdRules.bedtime_parent_speed_mult(300.0)).is_equal(high)


func test_day_third_catch_plops_and_resets() -> void:
	var first: Dictionary = HllHouseholdRules.register_caught(state, false)
	var second: Dictionary = HllHouseholdRules.register_caught(state, false)
	assert_bool(first["plopped"]).is_false()
	assert_bool(second["plopped"]).is_false()
	var third: Dictionary = HllHouseholdRules.register_caught(state, false)
	assert_bool(third["plopped"]).is_true()
	assert_bool(third["failed"]).is_false()
	assert_int(state.get_q(&"caught_today")).is_equal(0)
	assert_float(state.get_q(&"suspicion")).is_equal(45.0)


func test_bedtime_third_catch_fails_escape() -> void:
	var first: Dictionary = HllHouseholdRules.register_caught(state, true)
	assert_bool(first["plopped"]).is_true()
	HllHouseholdRules.register_caught(state, true)
	var third: Dictionary = HllHouseholdRules.register_caught(state, true)
	assert_bool(third["failed"]).is_true()


# --- vision ---------------------------------------------------------------


func test_sees_target_in_front_within_range() -> void:
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, Vector2(150, 20), 250.0, 30.0
			)
		)
		. is_true()
	)


func test_does_not_see_behind_or_far() -> void:
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, Vector2(-150, 0), 250.0, 30.0
			)
		)
		. is_false()
	)
	(
		assert_bool(
			HllHouseholdRules.parent_sees(Vector2.ZERO, Vector2.RIGHT, Vector2(300, 0), 250.0, 30.0)
		)
		. is_false()
	)


func test_does_not_see_outside_the_wedge() -> void:
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, Vector2(100, 100), 250.0, 30.0
			)
		)
		. is_false()
	)


func test_notices_a_very_close_target_from_any_side() -> void:
	(
		assert_bool(
			HllHouseholdRules.parent_sees(Vector2.ZERO, Vector2.RIGHT, Vector2(-20, 0), 250.0, 30.0)
		)
		. is_true()
	)


func test_hidden_target_is_never_seen() -> void:
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, Vector2(20, 0), 250.0, 30.0, true
			)
		)
		. is_false()
	)


func test_sneaking_shortens_the_range() -> void:
	var target := Vector2(200, 0)
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, target, 250.0, 30.0, false, false
			)
		)
		. is_true()
	)
	(
		assert_bool(
			HllHouseholdRules.parent_sees(
				Vector2.ZERO, Vector2.RIGHT, target, 250.0, 30.0, false, true
			)
		)
		. is_false()
	)


func test_vision_polygon_starts_at_apex_and_spans_range() -> void:
	var poly: PackedVector2Array = HllHouseholdRules.vision_polygon(Vector2.RIGHT, 100.0, 30.0, 4)
	assert_int(poly.size()).is_equal(6)
	assert_vector(poly[0]).is_equal(Vector2.ZERO)
	assert_float(poly[3].length()).is_equal_approx(100.0, 0.01)
