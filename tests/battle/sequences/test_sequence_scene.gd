extends GdUnitTestSuite
## Input mapping, the draw lists of the kinds, and the runner scene.

const RUNNER := "res://game/scenes/battle/sequences/sequence_runner.tscn"
const SHAPES: Array[String] = ["rect", "circle", "line", "label"]


func _key(code: Key, pressed: bool = true, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	event.echo = echo
	return event


func _button(index: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = pressed
	event.device = 2
	return event


func _stick(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	event.device = 1
	return event


# ---------------------------------------------------------------- input


func test_keys_map_like_the_rhythm_lanes() -> void:
	var input := HllSequenceInput.new()
	var expected := {
		KEY_LEFT: HllSequenceInput.Pad.LEFT,
		KEY_D: HllSequenceInput.Pad.LEFT,
		KEY_DOWN: HllSequenceInput.Pad.DOWN,
		KEY_F: HllSequenceInput.Pad.DOWN,
		KEY_UP: HllSequenceInput.Pad.UP,
		KEY_J: HllSequenceInput.Pad.UP,
		KEY_RIGHT: HllSequenceInput.Pad.RIGHT,
		KEY_K: HllSequenceInput.Pad.RIGHT,
		KEY_SPACE: HllSequenceInput.Pad.ACTION,
		KEY_ENTER: HllSequenceInput.Pad.ACTION,
	}
	for code: Key in expected:
		var down := input.translate(_key(code))
		assert_int(int(down["control"])).is_equal(int(expected[code]))
		assert_bool(bool(down["down"])).is_true()
		assert_bool(bool(input.translate(_key(code, false))["down"])).is_false()
	assert_bool(input.translate(_key(KEY_LEFT, true, true)).is_empty()).is_true()
	assert_bool(input.translate(_key(KEY_Q)).is_empty()).is_true()
	assert_bool(input.translate(InputEventMouseMotion.new()).is_empty()).is_true()


func test_controller_buttons_and_sticks_map_to_the_same_controls() -> void:
	var input := HllSequenceInput.new()
	assert_int(int(input.translate(_button(JOY_BUTTON_DPAD_LEFT))["control"])).is_equal(
		HllSequenceInput.Pad.LEFT
	)
	assert_int(int(input.translate(_button(JOY_BUTTON_A))["control"])).is_equal(
		HllSequenceInput.Pad.DOWN
	)
	assert_int(int(input.translate(_button(JOY_BUTTON_START))["control"])).is_equal(
		HllSequenceInput.Pad.ACTION
	)
	assert_int(int(input.translate(_button(JOY_BUTTON_A))["device"])).is_equal(2)
	assert_bool(input.translate(_button(JOY_BUTTON_GUIDE)).is_empty()).is_true()
	# A stick pushed and held presses once; the middle releases it.
	var push := input.translate(_stick(JOY_AXIS_LEFT_X, 0.9))
	assert_int(int(push["control"])).is_equal(HllSequenceInput.Pad.RIGHT)
	assert_bool(bool(push["down"])).is_true()
	assert_bool(input.translate(_stick(JOY_AXIS_LEFT_X, 0.95)).is_empty()).is_true()
	assert_bool(input.translate(_stick(JOY_AXIS_LEFT_X, 0.4)).is_empty()).is_true()
	var release := input.translate(_stick(JOY_AXIS_LEFT_X, 0.0))
	assert_bool(bool(release["down"])).is_false()
	assert_int(int(input.translate(_stick(JOY_AXIS_LEFT_Y, -0.8))["control"])).is_equal(
		HllSequenceInput.Pad.UP
	)
	assert_bool(input.translate(_stick(JOY_AXIS_RIGHT_X, 1.0)).is_empty()).is_true()


func test_lanes_follow_left_down_up_right() -> void:
	assert_int(HllSequenceInput.lane_of(HllSequenceInput.Pad.LEFT)).is_equal(0)
	assert_int(HllSequenceInput.lane_of(HllSequenceInput.Pad.DOWN)).is_equal(1)
	assert_int(HllSequenceInput.lane_of(HllSequenceInput.Pad.UP)).is_equal(2)
	assert_int(HllSequenceInput.lane_of(HllSequenceInput.Pad.RIGHT)).is_equal(3)
	assert_int(HllSequenceInput.lane_of(HllSequenceInput.Pad.ACTION)).is_equal(-1)


func test_every_kind_can_be_played_from_controls_alone() -> void:
	for kind in HllSequenceRegistry.kinds():
		var sequence := HllSequenceBot.make(kind, 5, 0.4, 1)
		var made := 0
		var t := 0.0
		for control in HllSequenceInput.Pad.values():
			t += 0.2
			sequence.advance(t)
			if (
				not sequence.control_event(control, true, t, 0).is_empty()
				or not sequence.poll(t + 1.0, 0).is_empty()
			):
				made += 1
		assert_int(made).is_greater(0)
		# A control from a slot that is not playing never reaches the log.
		var stray := sequence.control_event(HllSequenceInput.Pad.ACTION, true, 1.0, 9)
		assert_bool(stray.is_empty() or not bool(sequence.input(stray)["accepted"])).is_true()


# ---------------------------------------------------------------- the draw lists


func test_every_kind_draws_only_known_shapes_inside_the_play_area() -> void:
	var colors := HllSequenceView.default_colors()
	for kind in HllSequenceRegistry.kinds():
		for players in [1, 3]:
			var sequence := HllSequenceBot.make(kind, 8, 0.6, players)
			HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
			var drawn := 0
			var t := 0.0
			while t <= sequence.duration_sec:
				for item in sequence.visual(t):
					drawn += 1
					assert_bool(SHAPES.has(String(item["shape"]))).is_true()
					assert_bool(colors.has(String(item["color"]))).is_true()
					for field: String in ["x", "y", "w", "h", "r", "x2", "y2"]:
						if item.has(field):
							assert_bool(is_finite(float(item[field]))).is_true()
					assert_float(float(item.get("x", 0.5))).is_between(-0.1, 1.1)
					assert_float(float(item.get("y", 0.5))).is_between(-0.1, 1.1)
				t += 0.37
			assert_int(drawn).is_greater(0)


func test_the_view_maps_fractions_to_pixels_and_survives_a_bad_color() -> void:
	var view: HllSequenceView = auto_free(HllSequenceView.new())
	add_child(view)
	view.area = Rect2(100, 50, 400, 200)
	assert_vector(view.point(0.5, 0.5)).is_equal(Vector2(300, 150))
	view.sequence = HllSequenceBot.make(&"crawl", 3, 0.3, 2)
	view.colors = {}
	view.caption = "caption"
	view.banner = "banner"
	view.queue_redraw()
	await await_idle_frame()
	assert_object(view.sequence).is_not_null()


# ---------------------------------------------------------------- the runner


func test_the_runner_plays_a_sequence_from_input_and_returns_the_log() -> void:
	var runner: HllSequenceRunner = auto_free(load(RUNNER).instantiate())
	add_child(runner)
	var sequence := HllSequenceBot.make(&"crawl", 3, 0.3, 1)
	var results: Array[Dictionary] = []
	runner.finished.connect(func(result: Dictionary) -> void: results.append(result))
	var sent: Array[Dictionary] = []
	runner.event_sent.connect(func(event: Dictionary, _fb: Dictionary) -> void: sent.append(event))
	runner.play(sequence, 0)
	# Input during the get-ready beat is not taken.
	runner._input(_key(KEY_LEFT))
	assert_int(sent.size()).is_equal(0)
	await await_millis(int(HllSequenceRunner.READY_SEC * 1000.0) + 300)
	runner._input(_key(KEY_LEFT))
	await await_millis(200)
	runner._input(_key(KEY_RIGHT))
	runner._input(_key(KEY_Q))
	assert_int(sent.size()).is_equal(2)
	runner.stop()
	assert_int(results.size()).is_equal(1)
	assert_int((results[0]["events"] as Array).size()).is_equal(2)
	assert_float(float(results[0]["score"])).is_between(0.0, 1.0)
	# What the runner logged is what the host replays.
	var replay := HllSequenceReplay.verify(&"crawl", 3, 0.3, [{}], results[0]["events"])
	assert_bool(bool(replay["ok"])).is_true()
	assert_float(float(replay["score"])).is_equal(float(results[0]["score"]))


func test_the_runner_refuses_a_sequence_that_was_not_set_up() -> void:
	var runner: HllSequenceRunner = auto_free(load(RUNNER).instantiate())
	add_child(runner)
	var result: Dictionary = await runner.play(HllMashSequence.new(), 0)
	assert_float(float(result["score"])).is_equal(0.0)
	var none: Dictionary = await runner.play(null, 0)
	assert_bool((none["events"] as Array).is_empty()).is_true()
