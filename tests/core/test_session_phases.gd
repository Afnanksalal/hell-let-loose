extends GdUnitTestSuite
## The session drives its phases through the phase machine, on the host and on clients.


func _rig(client_count: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(client_count)
	return rig


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func test_the_host_walks_the_full_cycle_and_the_client_follows() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	var seen: Array[int] = []
	client_session.phase_changed.connect(func(p: Phase.Id) -> void: seen.append(p))
	rig.host_session.start()
	for i in 5:
		rig.host_session.advance()
	assert_bool(await rig.wait_until(func() -> bool: return seen.size() >= 6)).is_true()
	assert_array(seen).is_equal(
		[
			Phase.Id.DAY,
			Phase.Id.SUNSET,
			Phase.Id.NIGHT,
			Phase.Id.DAWN,
			Phase.Id.RESULT,
			Phase.Id.DAY
		]
	)
	assert_int(rig.host_net.state.day_index).is_equal(1)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return rig.client_nets[0].state.day_index == 1)
		)
		. is_true()
	)
	assert_int(client_session.phase).is_equal(Phase.Id.DAY)


func test_only_the_host_can_start_or_advance() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	client_session.start()
	client_session.advance()
	assert_bool(client_session.running).is_false()
	assert_int(client_session.phase).is_equal(Phase.Id.DAY)


func test_a_client_ignores_a_phase_that_is_not_one() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	rig.host_session.start()
	assert_bool(await rig.wait_until(func() -> bool: return client_session.running)).is_true()
	var seen: Array[int] = []
	client_session.phase_changed.connect(func(p: Phase.Id) -> void: seen.append(p))
	for bad: Variant in [9, -1, "night", 1.5, null, 1 << 40]:
		client_session._cl_phase(bad, 0)
	client_session._cl_phase(0, -3)
	client_session._cl_phase(0, "x")
	assert_array(seen).is_empty()
	assert_int(client_session.phase).is_equal(Phase.Id.DAY)


func test_a_phase_the_client_already_has_is_not_announced_twice() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	rig.host_session.start()
	assert_bool(await rig.wait_until(func() -> bool: return client_session.running)).is_true()
	var seen: Array[int] = []
	client_session.phase_changed.connect(func(p: Phase.Id) -> void: seen.append(p))
	client_session._cl_phase(0, 0)
	client_session._cl_phase(0, 0)
	assert_array(seen).is_empty()
	client_session._cl_phase(1, 0)
	client_session._cl_phase(1, 0)
	assert_array(seen).is_equal([Phase.Id.SUNSET])


func test_a_timer_that_runs_out_after_the_phase_moved_on_changes_nothing() -> void:
	var rig := _rig(0)
	rig.host_net.host(rig.port)
	rig.host_session.phase_time_limit = 30.0
	rig.host_session.start()
	var stale := rig.host_session.machine.serial
	rig.host_session.advance()
	assert_int(rig.host_session.phase).is_equal(Phase.Id.SUNSET)
	rig.host_session.machine.advance(stale)
	assert_int(rig.host_session.phase).is_equal(Phase.Id.SUNSET)
	rig.host_session._on_timer()
	assert_int(rig.host_session.phase).is_equal(Phase.Id.NIGHT)


func test_losing_the_host_stops_the_run_and_a_new_connection_starts_fresh() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	rig.host_session.start()
	rig.host_session.advance()
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return client_session.phase == Phase.Id.SUNSET)
		)
		. is_true()
	)
	client_session._on_host_lost()
	assert_bool(client_session.running).is_false()
	assert_int(client_session.phase).is_equal(Phase.Id.DAY)
	client_session._on_connected()
	assert_bool(client_session.running).is_false()
