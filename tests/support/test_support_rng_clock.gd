extends GdUnitTestSuite
## The test helpers have to be trustworthy before other tests lean on them.


func test_same_seed_gives_same_stream() -> void:
	var a := HllTestRng.new(42)
	var b := HllTestRng.new(42)
	for i in 50:
		assert_int(a.int_in(0, 1000000)).is_equal(b.int_in(0, 1000000))
	assert_array(a.bytes(16)).is_equal(b.bytes(16))
	assert_str(a.text(10)).is_equal(b.text(10))


func test_different_seed_gives_different_stream() -> void:
	assert_str(HllTestRng.new(1).text(32)).is_not_equal(HllTestRng.new(2).text(32))


func test_rng_does_not_touch_global_random_state() -> void:
	seed(7)
	var expected: int = randi()
	seed(7)
	var rng := HllTestRng.new(99)
	rng.int_in(0, 100)
	rng.bytes(8)
	assert_int(randi()).is_equal(expected)


func test_fork_is_stable_and_independent() -> void:
	var parent := HllTestRng.new(5)
	var first: String = parent.fork("net").text(12)
	parent.int_in(0, 10)
	assert_str(parent.fork("net").text(12)).is_equal(first)
	assert_str(parent.fork("save").text(12)).is_not_equal(first)


func test_int_in_includes_both_ends_and_stays_inside() -> void:
	var rng := HllTestRng.new(3)
	var seen: Dictionary = {}
	for i in 400:
		var value: int = rng.int_in(2, 5)
		assert_bool(value >= 2 and value <= 5).is_true()
		seen[value] = true
	assert_int(seen.size()).is_equal(4)


func test_chance_extremes_are_exact() -> void:
	var rng := HllTestRng.new(3)
	for i in 100:
		assert_bool(rng.chance(0.0)).is_false()
		assert_bool(rng.chance(1.0)).is_true()


func test_shuffled_keeps_items_and_leaves_input() -> void:
	var rng := HllTestRng.new(8)
	var input: Array = [1, 2, 3, 4, 5, 6]
	var out: Array = rng.shuffled(input)
	assert_array(input).is_equal([1, 2, 3, 4, 5, 6])
	out.sort()
	assert_array(out).is_equal(input)


func test_clock_runs_callbacks_in_time_order_with_ties_in_schedule_order() -> void:
	var clock := HllFakeClock.new()
	var order: Array[String] = []
	clock.schedule(30, func() -> void: order.append("c"))
	clock.schedule(10, func() -> void: order.append("a"))
	clock.schedule(10, func() -> void: order.append("b"))
	assert_int(clock.advance(9)).is_equal(0)
	assert_int(clock.advance(1)).is_equal(2)
	assert_int(clock.advance(100)).is_equal(1)
	assert_array(order).is_equal(["a", "b", "c"])
	assert_int(clock.now_msec).is_equal(110)


func test_clock_callback_sees_its_own_due_time() -> void:
	var clock := HllFakeClock.new()
	var seen: Array[int] = []
	clock.schedule(25, func() -> void: seen.append(clock.now_msec))
	clock.advance(100)
	assert_array(seen).is_equal([25])


func test_clock_runs_work_scheduled_inside_the_window() -> void:
	var clock := HllFakeClock.new()
	var hits: Array[int] = []
	clock.schedule(
		10,
		func() -> void:
			hits.append(clock.now_msec)
			clock.schedule(10, func() -> void: hits.append(clock.now_msec))
	)
	clock.advance(30)
	assert_array(hits).is_equal([10, 20])


func test_clock_cancel_removes_only_that_callback() -> void:
	var clock := HllFakeClock.new()
	var hits: Array[String] = []
	var id: int = clock.schedule(5, func() -> void: hits.append("cancelled"))
	clock.schedule(5, func() -> void: hits.append("kept"))
	assert_bool(clock.cancel(id)).is_true()
	assert_bool(clock.cancel(id)).is_false()
	clock.advance(5)
	assert_array(hits).is_equal(["kept"])


func test_clock_advance_until_idle_respects_limit() -> void:
	var clock := HllFakeClock.new()
	var hits: Array[int] = [0]
	clock.schedule(100, func() -> void: hits[0] += 1)
	clock.schedule(5000, func() -> void: hits[0] += 10)
	assert_int(clock.advance_until_idle(1000)).is_equal(1)
	assert_int(hits[0]).is_equal(1)
	assert_int(clock.pending_count()).is_equal(1)
	assert_int(clock.advance_until_idle()).is_equal(1)
	assert_int(hits[0]).is_equal(11)
