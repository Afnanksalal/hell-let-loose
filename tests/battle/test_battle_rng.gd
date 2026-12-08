extends GdUnitTestSuite
## The seeded generator behind every random choice in a battle.


func test_same_seed_same_sequence() -> void:
	var a := HllBattleRng.from_seed(42)
	var b := HllBattleRng.from_seed(42)
	for _i in 100:
		assert_int(a.next_u32()).is_equal(b.next_u32())
	assert_int(a.draws).is_equal(100)


func test_different_seeds_differ() -> void:
	var a := HllBattleRng.from_seed(1)
	var b := HllBattleRng.from_seed(2)
	var same := 0
	for _i in 50:
		if a.next_u32() == b.next_u32():
			same += 1
	assert_int(same).is_less(3)


func test_zero_and_negative_seeds_never_stick_at_zero() -> void:
	for seed_value in [0, -1, -987654321, 4294967296, 9223372036854775807]:
		var rng := HllBattleRng.from_seed(seed_value)
		assert_int(rng.state).is_not_equal(0)
		var values := {}
		for _i in 20:
			values[rng.next_u32()] = true
		assert_int(values.size()).is_equal(20)


func test_float_stays_in_unit_interval_and_is_balanced() -> void:
	var rng := HllBattleRng.from_seed(5)
	var total := 0.0
	for _i in 10000:
		var value := rng.next_float()
		assert_bool(value >= 0.0 and value < 1.0).is_true()
		total += value
	assert_float(total / 10000.0).is_between(0.47, 0.53)


func test_range_int_bounds_and_swapped_arguments() -> void:
	var rng := HllBattleRng.from_seed(9)
	var seen := {}
	for _i in 500:
		var value := rng.range_int(3, 7)
		assert_int(value).is_between(3, 7)
		seen[value] = true
		assert_int(rng.range_int(7, 3)).is_between(3, 7)
	assert_int(seen.size()).is_equal(5)
	assert_int(rng.range_int(4, 4)).is_equal(4)


func test_chance_extremes() -> void:
	var rng := HllBattleRng.from_seed(11)
	for _i in 100:
		assert_bool(rng.chance(0.0)).is_false()
		assert_bool(rng.chance(1.0)).is_true()
