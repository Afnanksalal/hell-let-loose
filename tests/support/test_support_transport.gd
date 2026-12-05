extends GdUnitTestSuite
## Delivery behaviour of the fake transport: delay, drop, duplicate, reorder, determinism.

var _clock: HllFakeClock
var _wire: HllFakeTransport
var _inbox: Array[Dictionary] = []


func before_test() -> void:
	_inbox = []
	_make_wire(1)


func _make_wire(seed_value: int) -> void:
	_clock = HllFakeClock.new()
	_wire = HllFakeTransport.new(_clock, HllTestRng.new(seed_value))
	_inbox = []
	_wire.register(
		2,
		func(from: int, message: Variant) -> void: _inbox.append({"from": from, "message": message})
	)


func _messages() -> Array:
	return _inbox.map(func(entry: Dictionary) -> Variant: return entry["message"])


func test_perfect_link_delivers_in_order_after_the_delay() -> void:
	_wire.set_default_link(HllFakeTransport.Link.delayed(40))
	_wire.send(1, 2, "a")
	_wire.send(1, 2, "b")
	_clock.advance(39)
	assert_array(_inbox).is_empty()
	_clock.advance(1)
	assert_array(_messages()).is_equal(["a", "b"])
	assert_int(_inbox[0]["from"]).is_equal(1)


func test_message_is_copied_on_send_and_on_delivery() -> void:
	var payload: Dictionary = {"list": [1, 2]}
	_wire.send(1, 2, payload)
	payload["list"].append(3)
	_clock.advance(1)
	var received: Dictionary = _inbox[0]["message"]
	assert_array(received["list"]).is_equal([1, 2])
	received["list"].append(99)
	assert_array(_wire.delivery_log[0]["message"]["list"]).is_equal([1, 2])


func test_full_drop_rate_delivers_nothing() -> void:
	_wire.set_default_link(HllFakeTransport.Link.lossy(1.0))
	for i in 20:
		assert_int(_wire.send(1, 2, i)).is_equal(0)
	_clock.advance_until_idle()
	assert_array(_inbox).is_empty()
	assert_int(_wire.dropped_count).is_equal(20)


func test_drop_next_drops_exactly_that_many() -> void:
	_wire.drop_next(1, 2, 2)
	for i in 4:
		_wire.send(1, 2, i)
	_clock.advance_until_idle()
	assert_array(_messages()).is_equal([2, 3])


func test_duplicate_rate_one_delivers_twice() -> void:
	var link := HllFakeTransport.Link.new()
	link.duplicate_rate = 1.0
	_wire.set_default_link(link)
	assert_int(_wire.send(1, 2, "x")).is_equal(2)
	_clock.advance_until_idle()
	assert_array(_messages()).is_equal(["x", "x"])
	assert_int(_wire.duplicated_count).is_equal(1)


func test_reorder_lets_a_later_message_overtake() -> void:
	var link := HllFakeTransport.Link.new()
	link.reorder_rate = 1.0
	link.reorder_extra_msec = 100
	_wire.set_default_link(link)
	for i in 30:
		_wire.send(1, 2, i)
	_clock.advance_until_idle()
	assert_int(_inbox.size()).is_equal(30)
	var sorted_copy: Array = _messages().duplicate()
	sorted_copy.sort()
	assert_array(sorted_copy).is_equal(range(30))
	assert_array(_messages()).is_not_equal(range(30))


func test_partition_blocks_both_directions_until_healed() -> void:
	var back: Array[Variant] = []
	_wire.register(1, func(_from: int, message: Variant) -> void: back.append(message))
	_wire.set_partitioned(1, 2, true)
	_wire.send(1, 2, "lost")
	_wire.send(2, 1, "lost too")
	_wire.set_partitioned(1, 2, false)
	_wire.send(1, 2, "ok")
	_clock.advance_until_idle()
	assert_array(_messages()).is_equal(["ok"])
	assert_array(back).is_empty()


func test_link_applies_to_one_direction_only() -> void:
	_wire.set_link(1, 2, HllFakeTransport.Link.lossy(1.0))
	var back: Array[Variant] = []
	_wire.register(1, func(_from: int, message: Variant) -> void: back.append(message))
	_wire.send(1, 2, "lost")
	_wire.send(2, 1, "arrives")
	_clock.advance_until_idle()
	assert_array(_inbox).is_empty()
	assert_array(back).is_equal(["arrives"])


func test_unregistered_destination_swallows_the_message() -> void:
	_wire.send(1, 9, "nobody home")
	_clock.advance_until_idle()
	assert_int(_wire.delivered_count).is_equal(0)
	assert_int(_wire.in_flight()).is_equal(0)


func test_same_seed_gives_the_same_delivery_schedule() -> void:
	var runs: Array = []
	for round in 2:
		_make_wire(77)
		_wire.set_default_link(HllFakeTransport.Link.hostile())
		for i in 100:
			_wire.send(1, 2, i)
			_clock.advance(3)
		_clock.advance_until_idle()
		runs.append(_wire.delivery_log.duplicate(true))
	assert_array(runs[0]).is_equal(runs[1])
	assert_int(runs[0].size()).is_greater(0)


func test_hostile_link_accounts_for_every_message() -> void:
	_wire.set_default_link(HllFakeTransport.Link.hostile())
	for i in 200:
		_wire.send(1, 2, i)
	_clock.advance_until_idle()
	assert_int(_wire.delivered_count).is_equal(
		_wire.sent_count - _wire.dropped_count + _wire.duplicated_count
	)
	assert_bool(_wire.dropped_count > 0 and _wire.duplicated_count > 0).is_true()
