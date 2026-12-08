extends GdUnitTestSuite
## The fuzz generators are deterministic and produce the shapes the fuzz suites rely on.


func test_random_variant_is_reproducible() -> void:
	var a: Array = []
	var b: Array = []
	for i in 40:
		a.append(var_to_str(HllFuzz.random_variant(HllTestRng.new(i))))
		b.append(var_to_str(HllFuzz.random_variant(HllTestRng.new(i))))
	assert_array(a).is_equal(b)


func test_random_variant_respects_depth_zero() -> void:
	var rng := HllTestRng.new(1)
	for i in 100:
		var value: Variant = HllFuzz.random_variant(rng, 0)
		assert_bool(value is Array or value is Dictionary).is_false()


func test_mutate_bytes_changes_input_but_not_the_original() -> void:
	var source: PackedByteArray = '{"version":1,"campaign":{}}'.to_utf8_buffer()
	var kept: PackedByteArray = source.duplicate()
	var rng := HllTestRng.new(11)
	var changed: int = 0
	for i in 100:
		if HllFuzz.mutate_bytes(rng, source) != source:
			changed += 1
	assert_array(source).is_equal(kept)
	assert_int(changed).is_greater(80)


func test_mutate_bytes_handles_empty_input() -> void:
	var rng := HllTestRng.new(2)
	for i in 50:
		HllFuzz.mutate_bytes(rng, PackedByteArray())


func test_mutate_variant_keeps_most_structure_at_low_rate() -> void:
	var source: Dictionary = {"a": [1, 2, 3], "b": {"c": "d"}, "e": 5}
	var rng := HllTestRng.new(4)
	var same: int = 0
	for i in 200:
		if var_to_str(HllFuzz.mutate_variant(rng, source, 0.02)) == var_to_str(source):
			same += 1
	assert_int(same).is_greater(100)


func test_deeply_nested_json_has_the_requested_depth() -> void:
	assert_str(HllFuzz.deeply_nested_json(3)).is_equal("[[[]]]")
