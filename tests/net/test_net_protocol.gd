extends GdUnitTestSuite
## The host's request protocol over real loopback sockets: schema, size, rate, phase,
## ownership, duplicates, player ids, reconnect, lobby transitions and personal looks.

const KIND: StringName = &"wave_hand"


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func _rig(clients: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(clients)
	return rig


func _connected(clients: int) -> HllTestRig:
	var rig := _rig(clients)
	assert_bool(await rig.connect_all()).is_true()
	return rig


## A rig whose game has started, so players who drop keep their slot for the grace period.
func _started(clients: int) -> HllTestRig:
	var rig := await _connected(clients)
	rig.host_session.start()
	await rig.wait_frames(5)
	return rig


func _counting(rig: HllTestRig, spec: HllActionSpec = null) -> Array[int]:
	var hits: Array[int] = [0]
	var handler := func(_sender: int, _payload: Dictionary) -> bool:
		hits[0] += 1
		return true
	var use: HllActionSpec = spec if spec != null else HllActionSpec.plain()
	assert_str(rig.host_net.register_action(KIND, use, handler)).is_empty()
	return hits


func _collect_rejections(net: HllNet) -> Array[String]:
	var reasons: Array[String] = []
	net.action_rejected.connect(
		func(_kind: StringName, reason: String) -> void: reasons.append(reason)
	)
	return reasons


# ---------------------------------------------------------------- request checks


func test_a_request_that_breaks_the_schema_never_reaches_the_handler() -> void:
	var rig := await _connected(1)
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["n"],
				"fields": {"n": {"type": "int", "min": 0, "max": 10}},
			}
		)
	)
	var hits := _counting(rig, spec)
	var client: HllNet = rig.client_nets[0]
	var reasons := _collect_rejections(client)
	for bad: Dictionary in [{}, {"n": 99}, {"n": "x"}, {"n": 1, "extra": true}]:
		assert_bool(client.request_action(KIND, bad)).is_true()
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 4)).is_true()
	assert_int(hits[0]).is_equal(0)
	for reason in reasons:
		assert_str(reason).starts_with("bad payload")
	# A refused request leaves the door open for the next valid one.
	client.request_action(KIND, {"n": 5})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 1)).is_true()


func test_an_oversized_payload_is_refused_before_any_check_runs() -> void:
	var rig := await _connected(1)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	var big: Dictionary = {}
	for i in HllNet.MAX_PAYLOAD_KEYS + 1:
		big["k%d" % i] = i
	assert_bool(client.request_action(KIND, big)).is_false()
	(
		assert_bool(
			client.request_action(KIND, {"text": "x".repeat(HllNetCodec.MAX_PAYLOAD_BYTES * 2)})
		)
		. is_false()
	)
	assert_bool(client.request_action(&"Bad Kind", {})).is_false()
	assert_int(hits[0]).is_equal(0)


func test_a_request_is_refused_in_a_phase_it_does_not_belong_to() -> void:
	var rig := await _started(1)
	var spec := HllActionSpec.plain()
	spec.require_running = true
	spec.phases = [Phase.Id.NIGHT]
	var hits := _counting(rig, spec)
	var client: HllNet = rig.client_nets[0]
	var reasons := _collect_rejections(client)
	client.request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("not allowed in this phase")
	rig.host_session.advance()
	rig.host_session.advance()
	assert_int(rig.host_session.phase).is_equal(Phase.Id.NIGHT)
	client.request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 1)).is_true()


func test_a_request_needs_a_running_game_when_the_spec_says_so() -> void:
	var rig := await _connected(1)
	var spec := HllActionSpec.plain()
	spec.require_running = true
	var hits := _counting(rig, spec)
	var reasons := _collect_rejections(rig.client_nets[0])
	rig.client_nets[0].request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("no game is running")
	assert_int(hits[0]).is_equal(0)


func test_a_player_can_only_act_for_what_it_owns() -> void:
	var rig := await _connected(2)
	var owners: Dictionary = {}
	for net: HllNet in rig.client_nets:
		owners["seat_%d" % net.pid_of(net.local_id())] = net.pid_of(net.local_id())
	var spec := HllActionSpec.plain()
	spec.owner_field = "seat"
	spec.owner_check = func(pid: int, value: Variant) -> bool: return owners.get(value, -1) == pid
	var hits := _counting(rig, spec)
	var first: HllNet = rig.client_nets[0]
	var second: HllNet = rig.client_nets[1]
	var reasons := _collect_rejections(first)
	var own_seat := "seat_%d" % first.pid_of(first.local_id())
	var other_seat := "seat_%d" % second.pid_of(second.local_id())
	first.request_action(KIND, {"seat": other_seat})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("not yours to act for")
	first.request_action(KIND, {"seat": own_seat})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 1)).is_true()


func test_a_handler_can_refuse_with_its_own_reason() -> void:
	var rig := await _connected(1)
	rig.host_net.register_handler(
		KIND, func(_s: int, _p: Dictionary) -> String: return "the cookie is gone"
	)
	var reasons := _collect_rejections(rig.client_nets[0])
	rig.client_nets[0].request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("the cookie is gone")


func test_only_the_host_can_run_a_host_only_request() -> void:
	var rig := await _connected(1)
	var spec := HllActionSpec.plain()
	spec.host_only = true
	var hits := _counting(rig, spec)
	var reasons := _collect_rejections(rig.client_nets[0])
	rig.client_nets[0].request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_bool(rig.host_net.request_action(KIND, {})).is_true()
	assert_int(hits[0]).is_equal(1)


func test_a_minimum_interval_between_requests_is_enforced_per_player() -> void:
	var rig := await _connected(1)
	var clock := HllFakeClock.new()
	rig.host_net.now_msec = func() -> int: return clock.now_msec
	var spec := HllActionSpec.plain()
	spec.min_interval_msec = 1000
	var hits := _counting(rig, spec)
	var client: HllNet = rig.client_nets[0]
	var reasons := _collect_rejections(client)
	client.request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 1)).is_true()
	client.request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("too soon after the last one")
	clock.advance(1000)
	client.request_action(KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 2)).is_true()


func test_a_request_id_runs_once_and_a_repeat_gets_the_first_answer() -> void:
	var rig := await _connected(1)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 500)
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 500)
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 500)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return rig.host_net.requests_replayed == 2)
		)
		. is_true()
	)
	assert_int(hits[0]).is_equal(1)
	assert_int(rig.host_net.requests_accepted).is_equal(1)
	# A different id is a new request.
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 501)
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == 2)).is_true()


func test_a_repeated_refusal_is_a_refusal_again_without_re_running_the_checks() -> void:
	var rig := await _connected(1)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	client.rpc_id(1, "_srv_request", "no_such_kind", {}, 700)
	client.rpc_id(1, "_srv_request", "no_such_kind", {}, 700)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return rig.host_net.requests_replayed == 1)
		)
		. is_true()
	)
	assert_int(rig.host_net.requests_rejected).is_equal(1)
	assert_int(hits[0]).is_equal(0)


func test_a_request_id_below_the_memory_floor_is_stale() -> void:
	var rig := await _connected(1)
	rig.host_net.rate = HllRateLimiter.new(1.0e9, 1.0e9)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	for id in HllNet.SEEN_LIMIT + 5:
		client.rpc_id(1, "_srv_request", "wave_hand", {}, 1000 + id)
	(
		assert_bool(await rig.wait_until(func() -> bool: return hits[0] == HllNet.SEEN_LIMIT + 5))
		. is_true()
	)
	var reasons := _collect_rejections(client)
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 1000)
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("stale request id")
	assert_int(hits[0]).is_equal(HllNet.SEEN_LIMIT + 5)


# ---------------------------------------------------------------- rate limit


func test_a_flood_is_cut_off_at_the_bucket_and_the_player_is_dropped() -> void:
	var rig := await _connected(2)
	rig.host_net.rate = HllRateLimiter.new(5.0, 0.0)
	var hits := _counting(rig)
	var flooder: HllNet = rig.client_nets[0]
	var flooder_id: int = flooder.local_id()
	var other_id: int = rig.client_nets[1].local_id()
	for i in 400:
		flooder.rpc_id(1, "_srv_request", "wave_hand", {}, 2000 + i)
	var gone := func() -> bool: return not rig.host_net.peers.has(flooder_id)
	assert_bool(await rig.wait_until(gone)).is_true()
	assert_int(hits[0]).is_less_equal(5)
	assert_bool(rig.host_net.peers.has(other_id)).is_true()


func test_the_refill_lets_a_calm_player_continue() -> void:
	var rig := await _connected(1)
	var clock := HllFakeClock.new()
	rig.host_net.now_msec = func() -> int: return clock.now_msec
	rig.host_net.rate = HllRateLimiter.new(3.0, 10.0)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	for i in 6:
		client.rpc_id(1, "_srv_request", "wave_hand", {}, 3000 + i)
	var cond_7 := func() -> bool:
		return rig.host_net.requests_accepted + rig.host_net.requests_rejected >= 3
	assert_bool(await rig.wait_until(cond_7)).is_true()
	await rig.wait_frames(10)
	var after_burst: int = hits[0]
	assert_int(after_burst).is_less_equal(3)
	clock.advance(1000)
	client.rpc_id(1, "_srv_request", "wave_hand", {}, 3100)
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] == after_burst + 1)).is_true()
