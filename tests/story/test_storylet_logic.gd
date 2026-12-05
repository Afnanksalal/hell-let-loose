extends GdUnitTestSuite
## Conditions, effects and text substitution of HllStorylet.


func _cond(quality: StringName, op: String, value: Variant = 0) -> Dictionary:
	return {"quality": quality, "op": op, "value": value}


func test_numeric_conditions() -> void:
	var state := CampaignState.new()
	state.set_q(&"suspicion", 40)
	assert_bool(HllStorylet.check_condition(_cond(&"suspicion", ">=", 40), state)).is_true()
	assert_bool(HllStorylet.check_condition(_cond(&"suspicion", ">=", 41), state)).is_false()
	assert_bool(HllStorylet.check_condition(_cond(&"suspicion", "<=", 40), state)).is_true()
	assert_bool(HllStorylet.check_condition(_cond(&"suspicion", "<=", 39), state)).is_false()
	assert_bool(HllStorylet.check_condition(_cond(&"suspicion", "==", 40), state)).is_true()


func test_missing_quality_reads_as_zero() -> void:
	var state := CampaignState.new()
	assert_bool(HllStorylet.check_condition(_cond(&"clue_count", "==", 0), state)).is_true()
	assert_bool(HllStorylet.check_condition(_cond(&"clue_count", ">=", 1), state)).is_false()


func test_flag_conditions() -> void:
	var state := CampaignState.new()
	assert_bool(HllStorylet.check_condition(_cond(&"vase_broken", "flag"), state)).is_false()
	assert_bool(HllStorylet.check_condition(_cond(&"vase_broken", "not_flag"), state)).is_true()
	state.set_q(&"vase_broken", true)
	assert_bool(HllStorylet.check_condition(_cond(&"vase_broken", "flag"), state)).is_true()
	assert_bool(HllStorylet.check_condition(_cond(&"vase_broken", "not_flag"), state)).is_false()


func test_equality_on_names() -> void:
	var state := CampaignState.new()
	state.set_q(&"night_enemy", &"sock_monster")
	(
		assert_bool(
			HllStorylet.check_condition(_cond(&"night_enemy", "==", &"sock_monster"), state)
		)
		. is_true()
	)
	(
		assert_bool(
			HllStorylet.check_condition(_cond(&"night_enemy", "==", &"haunted_mobile"), state)
		)
		. is_false()
	)


func test_unknown_op_is_false() -> void:
	var state := CampaignState.new()
	assert_bool(HllStorylet.check_condition(_cond(&"x", "~~"), state)).is_false()


func test_all_conditions_must_hold() -> void:
	var storylet := HllStorylet.new()
	storylet.conditions = [_cond(&"vase_broken", "flag"), _cond(&"suspicion", ">=", 10)]
	var state := CampaignState.new()
	state.set_q(&"vase_broken", true)
	assert_bool(storylet.conditions_met(state)).is_false()
	state.set_q(&"suspicion", 10)
	assert_bool(storylet.conditions_met(state)).is_true()


func test_effects_set_and_add() -> void:
	var state := CampaignState.new()
	HllStorylet.apply_effect({"quality": &"dog_friend", "op": "set", "value": true}, state)
	HllStorylet.apply_effect({"quality": &"clue_count", "op": "add", "value": 1}, state)
	HllStorylet.apply_effect({"quality": &"clue_count", "op": "add", "value": 2}, state)
	assert_bool(state.has_flag(&"dog_friend")).is_true()
	assert_float(float(state.get_q(&"clue_count"))).is_equal(3.0)


func test_suspicion_is_clamped() -> void:
	var state := CampaignState.new()
	HllStorylet.apply_effect({"quality": &"suspicion", "op": "add", "value": 250}, state)
	assert_float(float(state.get_q(&"suspicion"))).is_equal(100.0)
	HllStorylet.apply_effect({"quality": &"suspicion", "op": "add", "value": -500}, state)
	assert_float(float(state.get_q(&"suspicion"))).is_equal(0.0)


func test_text_substitution() -> void:
	var storylet := HllStorylet.new()
	storylet.text = "Clues: {clue_count}, mood: {mood}, none: {missing}."
	var state := CampaignState.new()
	state.set_q(&"clue_count", 3.0)
	state.set_q(&"mood", &"grumpy")
	assert_str(storylet.render_text(state)).is_equal("Clues: 3, mood: grumpy, none: 0.")
