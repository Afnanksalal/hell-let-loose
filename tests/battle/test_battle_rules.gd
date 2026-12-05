extends GdUnitTestSuite
## Damage scaling, bounds on client claims and the forgotten-move rule.


func test_damage_scales_with_accuracy() -> void:
	assert_float(HllBattleRules.damage_for(10.0, 0.0)).is_equal_approx(4.0, 0.0001)
	assert_float(HllBattleRules.damage_for(10.0, 1.0)).is_equal_approx(15.0, 0.0001)
	assert_float(HllBattleRules.damage_for(10.0, 0.5)).is_equal_approx(9.5, 0.0001)


func test_damage_clamps_accuracy_outside_zero_to_one() -> void:
	assert_float(HllBattleRules.damage_for(10.0, -4.0)).is_equal_approx(4.0, 0.0001)
	assert_float(HllBattleRules.damage_for(10.0, 9.0)).is_equal_approx(15.0, 0.0001)


func test_defense_accuracy_cuts_damage() -> void:
	assert_float(HllBattleRules.defended_scale(0.0)).is_equal_approx(1.3, 0.0001)
	assert_float(HllBattleRules.defended_scale(1.0)).is_equal_approx(0.2, 0.0001)


func test_bounded_accuracy_keeps_valid_values_and_zeroes_the_rest() -> void:
	assert_float(HllBattleRules.bounded_accuracy(0.6)).is_equal(0.6)
	assert_float(HllBattleRules.bounded_accuracy(-0.2)).is_equal(0.0)
	assert_float(HllBattleRules.bounded_accuracy(1.7)).is_equal(1.0)
	assert_float(HllBattleRules.bounded_accuracy(NAN)).is_equal(0.0)
	assert_float(HllBattleRules.bounded_accuracy(INF)).is_equal(0.0)


func test_a_crit_needs_the_accuracy_the_engine_accepts() -> void:
	assert_bool(HllBattleRules.bounded_crit(true, 0.95)).is_true()
	assert_bool(HllBattleRules.bounded_crit(true, HllBattleEngine.CRIT_MIN_ACCURACY)).is_true()
	assert_bool(HllBattleRules.bounded_crit(true, 0.5)).is_false()
	assert_bool(HllBattleRules.bounded_crit(false, 1.0)).is_false()
	assert_bool(HllBattleRules.bounded_crit(true, NAN)).is_false()


func test_a_bounded_claim_is_accepted_by_the_engine() -> void:
	var engine := HllBattleFixture.engine(5, 1)
	var accuracy := HllBattleRules.bounded_accuracy(2.5)
	var crit := HllBattleRules.bounded_crit(true, accuracy)
	var receipt := engine.submit(
		&"baby_0",
		1,
		&"binky_blast",
		&"sock_monster",
		accuracy,
		HllBattleRules.bounded_accuracy(NAN),
		crit,
		HllBattleFixture.at(engine, &"binky_blast")
	)
	assert_bool(receipt.accepted).is_true()


func test_forgotten_reads_the_memory_object_first() -> void:
	var campaign := CampaignState.new()
	var memory := HllMemory.new()
	memory.learn(&"nap_shield", campaign, 0.1)
	memory.learn(&"binky_blast", campaign, 0.5)
	assert_bool(HllBattleRules.is_forgotten(&"nap_shield", campaign, memory)).is_true()
	assert_bool(HllBattleRules.is_forgotten(&"binky_blast", campaign, memory)).is_false()
	# A move the memory has never seen counts as known.
	assert_bool(HllBattleRules.is_forgotten(&"cuddle_heal", campaign, memory)).is_false()


func test_forgotten_falls_back_to_the_replicated_quality_without_a_memory() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	campaign.set_q(&"mem_binky_blast", 0.2)
	assert_bool(HllBattleRules.is_forgotten(&"nap_shield", campaign, null)).is_true()
	assert_bool(HllBattleRules.is_forgotten(&"binky_blast", campaign, null)).is_false()
	assert_bool(HllBattleRules.is_forgotten(&"cuddle_heal", campaign, null)).is_false()


func test_usable_ids_keep_their_order() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_diaper_bomb", 0.0)
	var ids: Array[StringName] = [&"tantrum_wail", &"diaper_bomb", &"binky_blast"]
	assert_array(HllBattleRules.usable_move_ids(ids, campaign, null)).is_equal(
		[&"tantrum_wail", &"binky_blast"]
	)
