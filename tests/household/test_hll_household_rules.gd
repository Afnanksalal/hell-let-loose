extends GdUnitTestSuite
## Household scene rules: the three-strikes count and the parent's vision.


# --- being caught -------------------------------------------------------


func test_day_third_catch_plops_and_resets() -> void:
	var first: Dictionary = HllHouseholdRules.register_caught(0, false)
	var second: Dictionary = HllHouseholdRules.register_caught(first["caught"], false)
	assert_bool(first["plopped"]).is_false()
	assert_bool(second["plopped"]).is_false()
	var third: Dictionary = HllHouseholdRules.register_caught(second["caught"], false)
	assert_bool(third["plopped"]).is_true()
	assert_bool(third["failed"]).is_false()
	assert_int(third["caught"]).is_equal(0)


func test_bedtime_third_catch_fails_escape() -> void:
	var first: Dictionary = HllHouseholdRules.register_caught(0, true)
	assert_bool(first["plopped"]).is_true()
	var second: Dictionary = HllHouseholdRules.register_caught(first["caught"], true)
	var third: Dictionary = HllHouseholdRules.register_caught(second["caught"], true)
	assert_bool(third["failed"]).is_true()
	assert_bool(third["plopped"]).is_false()


func test_a_negative_count_starts_from_nothing() -> void:
	assert_int(HllHouseholdRules.register_caught(-7, false)["caught"]).is_equal(1)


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
