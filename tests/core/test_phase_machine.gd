# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The authoritative phase machine: transitions, guards, duplicates and interruption.


func _running(first_day: int = 0) -> HllPhaseMachine:
	var machine := HllPhaseMachine.new()
	machine.start(first_day)
	return machine


func _walk_to(machine: HllPhaseMachine, target: Phase.Id) -> void:
	while machine.phase != target:
		assert_bool(machine.advance().applied()).is_true()


# --- happy path --------------------------------------------------------------


func test_a_new_machine_is_not_running_and_refuses_moves() -> void:
	var machine := HllPhaseMachine.new()
	assert_bool(machine.running).is_false()
	assert_int(machine.advance().code).is_equal(HllPhaseMachine.Code.NOT_RUNNING)


func test_start_enters_day_of_the_given_day() -> void:
	var machine := HllPhaseMachine.new()
	var out := machine.start(4)
	assert_bool(out.applied()).is_true()
	assert_int(machine.phase).is_equal(Phase.Id.DAY)
	assert_int(machine.day).is_equal(4)
	assert_bool(machine.running).is_true()


func test_a_full_cycle_visits_every_phase_and_counts_the_day_once() -> void:
	var machine := _running()
	var seen: Array[int] = []
	machine.phase_changed.connect(
		func(_f: Phase.Id, to: Phase.Id, _d: int) -> void: seen.append(to)
	)
	for i in 5:
		assert_bool(machine.advance().applied()).is_true()
	assert_array(seen).is_equal(
		[Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN, Phase.Id.RESULT, Phase.Id.DAY]
	)
	assert_int(machine.day).is_equal(1)


func test_the_day_only_rises_when_result_wraps_to_day() -> void:
	var machine := _running(2)
	_walk_to(machine, Phase.Id.RESULT)
	assert_int(machine.day).is_equal(2)
	machine.advance()
	assert_int(machine.day).is_equal(3)


func test_legacy_names_are_the_same_phases() -> void:
	assert_int(Phase.Id.BEDTIME).is_equal(Phase.Id.SUNSET)
	assert_int(Phase.Id.MORNING).is_equal(Phase.Id.DAWN)
	assert_str(Phase.label(Phase.Id.RESULT)).is_equal("Result")
	assert_int(Phase.next(Phase.Id.RESULT)).is_equal(Phase.Id.DAY)


func test_sunset_may_skip_the_night() -> void:
	var machine := _running()
	machine.advance()
	var out := machine.request(Phase.Id.DAWN)
	assert_bool(out.applied()).is_true()
	assert_int(machine.phase).is_equal(Phase.Id.DAWN)


func test_the_owner_can_keep_the_day_counter() -> void:
	var machine := HllPhaseMachine.new(false)
	machine.start(7)
	_walk_to(machine, Phase.Id.RESULT)
	machine.advance()
	assert_int(machine.phase).is_equal(Phase.Id.DAY)
	assert_int(machine.day).is_equal(7)


# --- duplicates --------------------------------------------------------------


func test_a_request_for_the_current_phase_is_a_harmless_duplicate() -> void:
	var machine := _running()
	var serial := machine.serial
	var out := machine.request(Phase.Id.DAY)
	assert_int(out.code).is_equal(HllPhaseMachine.Code.DUPLICATE)
	assert_bool(out.ok()).is_true()
	assert_int(machine.serial).is_equal(serial)


func test_two_requests_made_from_the_same_serial_move_the_game_once() -> void:
	var machine := _running()
	var seen := machine.serial
	assert_bool(machine.advance(seen).applied()).is_true()
	var second := machine.advance(seen)
	assert_int(second.code).is_equal(HllPhaseMachine.Code.DUPLICATE)
	assert_int(machine.phase).is_equal(Phase.Id.SUNSET)


func test_a_repeated_request_id_is_not_applied_twice() -> void:
	var machine := _running()
	assert_bool(machine.advance(HllPhaseMachine.ANY_SERIAL, &"req-1").applied()).is_true()
	var again := machine.advance(HllPhaseMachine.ANY_SERIAL, &"req-1")
	assert_int(again.code).is_equal(HllPhaseMachine.Code.DUPLICATE)
	assert_int(machine.phase).is_equal(Phase.Id.SUNSET)


func test_a_rejected_request_id_can_be_retried() -> void:
	var machine := _running()
	assert_int(machine.request(Phase.Id.NIGHT, HllPhaseMachine.ANY_SERIAL, &"r").code).is_equal(
		HllPhaseMachine.Code.NOT_ALLOWED
	)
	(
		assert_bool(machine.request(Phase.Id.SUNSET, HllPhaseMachine.ANY_SERIAL, &"r").applied())
		. is_true()
	)


func test_old_request_ids_are_forgotten_after_the_limit() -> void:
	var machine := _running()
	machine.advance(HllPhaseMachine.ANY_SERIAL, &"first")
	for i in HllPhaseMachine.RECENT_LIMIT:
		machine.advance(HllPhaseMachine.ANY_SERIAL, StringName("id_%d" % i))
	# "first" has left the window, so reusing it is treated as a new request.
	var out := machine.advance(HllPhaseMachine.ANY_SERIAL, &"first")
	assert_bool(out.applied()).is_true()


# --- invalid requests --------------------------------------------------------


func test_skipping_a_phase_is_not_allowed() -> void:
	var machine := _running()
	var out := machine.request(Phase.Id.NIGHT)
	assert_int(out.code).is_equal(HllPhaseMachine.Code.NOT_ALLOWED)
	assert_bool(out.ok()).is_false()
	assert_int(machine.phase).is_equal(Phase.Id.DAY)


func test_going_backwards_is_not_allowed() -> void:
	var machine := _running()
	machine.advance()
	assert_int(machine.request(Phase.Id.DAY).code).is_equal(HllPhaseMachine.Code.NOT_ALLOWED)


func test_targets_that_are_not_phases_are_refused() -> void:
	var machine := _running()
	for bad: int in [-1, 5, 99, 1 << 40, -(1 << 40)]:
		assert_int(machine.request(bad).code).is_equal(HllPhaseMachine.Code.INVALID_TARGET)
	assert_int(machine.phase).is_equal(Phase.Id.DAY)


func test_a_serial_from_the_future_or_below_any_is_refused() -> void:
	var machine := _running()
	assert_int(machine.advance(machine.serial + 1).code).is_equal(
		HllPhaseMachine.Code.INVALID_SERIAL
	)
	assert_int(machine.advance(-2).code).is_equal(HllPhaseMachine.Code.INVALID_SERIAL)
	assert_int(machine.phase).is_equal(Phase.Id.DAY)


func test_start_refuses_a_day_out_of_range() -> void:
	var machine := HllPhaseMachine.new()
	assert_int(machine.start(-1).code).is_equal(HllPhaseMachine.Code.INVALID_TARGET)
	assert_int(machine.start(HllPhaseMachine.MAX_DAY + 1).code).is_equal(
		HllPhaseMachine.Code.INVALID_TARGET
	)
	assert_bool(machine.running).is_false()


func test_the_day_limit_stops_the_wrap() -> void:
	var machine := _running(HllPhaseMachine.MAX_DAY)
	_walk_to(machine, Phase.Id.RESULT)
	var out := machine.advance()
	assert_int(out.code).is_equal(HllPhaseMachine.Code.GUARD_FAILED)
	assert_int(machine.day).is_equal(HllPhaseMachine.MAX_DAY)


# --- guards ------------------------------------------------------------------


func test_a_guard_blocks_a_move_with_its_reason() -> void:
	var machine := _running()
	machine.add_guard(
		Phase.Id.DAY, Phase.Id.SUNSET, func(_c: Dictionary) -> String: return "chores undone"
	)
	var out := machine.advance()
	assert_int(out.code).is_equal(HllPhaseMachine.Code.GUARD_FAILED)
	assert_str(out.reason).is_equal("chores undone")
	assert_int(machine.phase).is_equal(Phase.Id.DAY)


func test_a_guard_sees_the_move_and_can_allow_it() -> void:
	var machine := _running(3)
	var seen: Array[Dictionary] = []
	machine.add_guard(
		Phase.Id.DAY,
		Phase.Id.SUNSET,
		func(c: Dictionary) -> String:
			seen.append(c)
			return ""
	)
	assert_bool(machine.advance().applied()).is_true()
	assert_int(seen.size()).is_equal(1)
	assert_int(seen[0]["day"]).is_equal(3)
	assert_int(seen[0]["to"]).is_equal(Phase.Id.SUNSET)


func test_every_guard_must_allow_and_guards_only_apply_to_their_edge() -> void:
	var machine := _running()
	machine.add_guard(Phase.Id.SUNSET, Phase.Id.NIGHT, func(_c: Dictionary) -> String: return "")
	machine.add_guard(
		Phase.Id.SUNSET, Phase.Id.NIGHT, func(_c: Dictionary) -> String: return "second says no"
	)
	assert_bool(machine.advance().applied()).is_true()
	assert_int(machine.advance().code).is_equal(HllPhaseMachine.Code.GUARD_FAILED)
	assert_bool(machine.request(Phase.Id.DAWN).applied()).is_true()


func test_a_guard_can_be_lifted() -> void:
	var machine := _running()
	machine.add_guard(Phase.Id.DAY, Phase.Id.SUNSET, func(_c: Dictionary) -> String: return "no")
	machine.clear_guards()
	assert_bool(machine.advance().applied()).is_true()


# --- interruption ------------------------------------------------------------


func test_an_interrupted_machine_refuses_every_move_until_resumed() -> void:
	var machine := _running()
	machine.advance()
	var reasons: Array[StringName] = []
	machine.interrupted.connect(func(r: StringName) -> void: reasons.append(r))
	assert_bool(machine.interrupt(&"peer_left")).is_true()
	assert_int(machine.advance().code).is_equal(HllPhaseMachine.Code.INTERRUPTED)
	assert_int(machine.request(Phase.Id.DAWN).code).is_equal(HllPhaseMachine.Code.INTERRUPTED)
	assert_int(machine.phase).is_equal(Phase.Id.SUNSET)
	assert_array(reasons).is_equal([&"peer_left"])


func test_resume_reports_the_phase_to_restart_and_unfreezes() -> void:
	var machine := _running(2)
	machine.advance()
	machine.interrupt(&"pause")
	var restarts: Array[int] = []
	machine.resumed.connect(func(p: Phase.Id, _d: int) -> void: restarts.append(p))
	assert_bool(machine.resume().applied()).is_true()
	assert_array(restarts).is_equal([Phase.Id.SUNSET])
	assert_bool(machine.advance().applied()).is_true()


func test_interrupting_twice_keeps_the_first_reason() -> void:
	var machine := _running()
	assert_bool(machine.interrupt(&"first")).is_true()
	assert_bool(machine.interrupt(&"second")).is_false()
	assert_str(String(machine.interrupt_reason)).is_equal("first")


func test_interrupting_a_stopped_machine_does_nothing() -> void:
	var machine := HllPhaseMachine.new()
	assert_bool(machine.interrupt(&"x")).is_false()
	assert_int(machine.resume().code).is_equal(HllPhaseMachine.Code.NOT_RUNNING)


func test_resume_without_an_interruption_is_a_duplicate() -> void:
	assert_int(_running().resume().code).is_equal(HllPhaseMachine.Code.DUPLICATE)


func test_a_very_long_interruption_reason_is_cut() -> void:
	var machine := _running()
	machine.interrupt(StringName("x".repeat(500)))
	assert_int(String(machine.interrupt_reason).length()).is_equal(
		HllPhaseMachine.MAX_REASON_LENGTH
	)


func test_a_request_made_before_an_interruption_cannot_land_after_resume_twice() -> void:
	var machine := _running()
	var seen := machine.serial
	machine.interrupt(&"net")
	assert_int(machine.advance(seen).code).is_equal(HllPhaseMachine.Code.INTERRUPTED)
	machine.resume()
	assert_bool(machine.advance(seen).applied()).is_true()
	assert_int(machine.advance(seen).code).is_equal(HllPhaseMachine.Code.DUPLICATE)


# --- reset and sync ----------------------------------------------------------


func test_reset_stops_the_run() -> void:
	var machine := _running()
	machine.advance()
	machine.reset()
	assert_bool(machine.running).is_false()
	assert_int(machine.phase).is_equal(Phase.Id.DAY)
	assert_int(machine.advance().code).is_equal(HllPhaseMachine.Code.NOT_RUNNING)


func test_sync_starts_a_client_and_announces_each_change_once() -> void:
	var machine := HllPhaseMachine.new()
	var seen: Array[int] = []
	machine.phase_changed.connect(
		func(_f: Phase.Id, to: Phase.Id, _d: int) -> void: seen.append(to)
	)
	assert_bool(machine.sync(0, 0).applied()).is_true()
	assert_int(machine.sync(0, 0).code).is_equal(HllPhaseMachine.Code.DUPLICATE)
	assert_bool(machine.sync(1, 0).applied()).is_true()
	assert_bool(machine.sync(0, 1).applied()).is_true()
	assert_array(seen).is_equal([Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAY])
	assert_int(machine.day).is_equal(1)


func test_sync_rejects_anything_that_is_not_a_phase_and_a_day() -> void:
	var machine := HllPhaseMachine.new()
	var bad: Array = [
		[null, 0], ["1", 0], [1.5, 0], [-1, 0], [5, 0], [0, -1], [0, "x"], [0, null], [0, 1.0e12]
	]
	for pair: Array in bad:
		assert_int(machine.sync(pair[0], pair[1]).code).is_equal(
			HllPhaseMachine.Code.INVALID_TARGET
		)
	assert_bool(machine.running).is_false()


func test_a_sync_after_an_interruption_clears_it() -> void:
	var machine := _running()
	machine.interrupt(&"net")
	assert_bool(machine.sync(0, 0).applied()).is_true()
	assert_bool(machine.is_interrupted).is_false()


# --- snapshot ----------------------------------------------------------------


func test_a_snapshot_restores_the_same_state() -> void:
	var machine := _running(5)
	machine.advance()
	machine.interrupt(&"quit")
	var copy := HllPhaseMachine.new()
	assert_bool(copy.restore(machine.to_dict()).applied()).is_true()
	assert_int(copy.phase).is_equal(Phase.Id.SUNSET)
	assert_int(copy.day).is_equal(5)
	assert_bool(copy.is_interrupted).is_true()
	assert_str(String(copy.interrupt_reason)).is_equal("quit")


func test_a_snapshot_that_went_through_json_restores() -> void:
	var machine := _running(5)
	machine.advance()
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(machine.to_dict()))
	var copy := HllPhaseMachine.new()
	assert_bool(copy.restore(parsed).applied()).is_true()
	assert_int(copy.day).is_equal(5)


func test_a_bad_snapshot_changes_nothing() -> void:
	var machine := _running(3)
	machine.advance()
	var good := machine.to_dict()
	var broken: Array[Dictionary] = []
	for key: String in good:
		var missing := good.duplicate()
		missing.erase(key)
		broken.append(missing)
	for patch: Dictionary in [
		{"phase": 9},
		{"phase": "day"},
		{"phase": 1.5},
		{"day": -1},
		{"day": 1.0e12},
		{"running": 1},
		{"interrupted": "yes"},
		{"reason": 5},
		{"reason": "x".repeat(200)},
		{"running": false, "interrupted": true},
	]:
		var merged := good.duplicate()
		merged.merge(patch, true)
		broken.append(merged)
	for data in broken:
		var out := machine.restore(data)
		assert_bool(out.ok()).is_false()
	assert_int(machine.phase).is_equal(Phase.Id.SUNSET)
	assert_int(machine.day).is_equal(3)
