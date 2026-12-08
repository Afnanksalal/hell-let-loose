extends GdUnitTestSuite
## Sends malformed messages over a real loopback ENet connection (the same decode path as
## production) and checks that the host and clients keep working. Endpoints and invariants
## live in HllFuzzNetTarget.
##
## Replay with HLL_FUZZ_SEED=<seed from the message>; run longer with HLL_FUZZ_ITERATIONS.

const SEED: int = 20260601
const ITERATIONS: int = 300
const BATCH: int = 25


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func _connected_rig(client_count: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(client_count)
	assert_bool(await rig.connect_all()).is_true()
	return rig


func _peer_ids(rig: HllTestRig) -> Array:
	var ids: Array = rig.host_net.peers.keys()
	ids.sort()
	return ids


func test_host_survives_malformed_client_messages() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var rig := await _connected_rig(2)
	var hits: Array[int] = [0]
	HllFuzzNetTarget.prepare(rig, hits)
	var expected_ids: Array = _peer_ids(rig)
	var state_before: String = var_to_str(rig.host_net.state.to_dict())
	var sender: Node = rig.client_nets[0].get_parent()
	for i in HllFuzz.env_iterations(ITERATIONS):
		var endpoint: Dictionary = rng.pick(HllFuzzNetTarget.HOST_BOUND)
		var args: Array = HllFuzzNetTarget.arguments_for(rng, endpoint)
		var node: Node = HllFuzzNetTarget.node_for(endpoint["side"], sender)
		node.callv("rpc_id", [HllNet.HOST_ID, endpoint["name"]] + args)
		if i % BATCH == BATCH - 1:
			await rig.wait_frames(3)
	await rig.wait_frames(10)
	var problem: String = HllFuzzNetTarget.problem_with(rig, expected_ids)
	assert_str(problem).override_failure_message("seed %d: %s" % [seed_value, problem]).is_empty()
	assert_str(var_to_str(rig.host_net.state.to_dict())).is_equal(state_before)
	# The host still serves a well-formed request from the same client afterwards.
	var before: int = hits[0]
	# Garbage used some request ids of this player; real clients count upwards, so the probe
	# continues above anything the garbage can have reached.
	rig.client_nets[0]._next_request_id = 1 << 40
	rig.client_nets[0].request_action(HllFuzzNetTarget.PROBE_KIND, {})
	assert_bool(await rig.wait_until(func() -> bool: return hits[0] > before)).is_true()


func test_clients_survive_malformed_host_messages() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED + 1)
	var rng := HllTestRng.new(seed_value)
	var rig := await _connected_rig(1)
	var expected_ids: Array = _peer_ids(rig)
	var client_id: int = rig.client_nets[0].local_id()
	var host_side: Node = rig.host_net.get_parent()
	for i in HllFuzz.env_iterations(ITERATIONS):
		var endpoint: Dictionary = rng.pick(HllFuzzNetTarget.CLIENT_BOUND)
		var args: Array = HllFuzzNetTarget.arguments_for(rng, endpoint)
		var node: Node = HllFuzzNetTarget.node_for(endpoint["side"], host_side)
		node.callv("rpc_id", [client_id, endpoint["name"]] + args)
		if i % BATCH == BATCH - 1:
			await rig.wait_frames(3)
	await rig.wait_frames(10)
	assert_int(rig.client_nets[0].mode).is_equal(HllNet.Mode.CLIENT)
	# A genuine host message still reaches the client.
	var received: Array[StringName] = []
	rig.client_nets[0].state_event.connect(
		func(kind: StringName, _p: Dictionary) -> void: received.append(kind)
	)
	rig.host_net.broadcast_event(&"after_fuzz", {})
	assert_bool(await rig.wait_until(func() -> bool: return received.has(&"after_fuzz"))).is_true()
	(
		assert_str(HllFuzzNetTarget.problem_with(rig, expected_ids))
		. override_failure_message("seed %d" % seed_value)
		. is_empty()
	)


func test_hostile_names_are_sanitised_on_join() -> void:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(0)
	var names: Array[String] = ["", "   ", "x".repeat(500), "\u0001\u0002bad", "\n\n", "\u202eRTL"]
	for i in names.size():
		var net := rig.add_client("Client%d" % i)
		net.local_name = names[i]
	assert_int(rig.start_host()).is_equal(OK)
	for i in names.size():
		assert_int(rig.join_client(i)).is_equal(OK)
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.host_net.peers.size() == names.size() + 1
			)
		)
		. is_true()
	)
	for id: int in rig.host_net.peers:
		var peer_name: String = rig.host_net.peers[id]["name"]
		assert_int(peer_name.length()).is_between(1, HllNet.MAX_NAME_LENGTH)
		for ch: String in peer_name:
			assert_bool(ch.unicode_at(0) >= 32).is_true()


func test_oversized_payload_is_rejected_by_the_host() -> void:
	var rig := await _connected_rig(1)
	var hits: Array[int] = [0]
	HllFuzzNetTarget.prepare(rig, hits)
	var rejected: Array[String] = []
	rig.host_net.action_rejected.connect(
		func(_kind: StringName, reason: String) -> void: rejected.append(reason)
	)
	var big: Dictionary = {}
	for i in HllNet.MAX_PAYLOAD_KEYS + 1:
		big["k%d" % i] = i
	assert_bool(rig.host_net.request_action(HllFuzzNetTarget.PROBE_KIND, big)).is_false()
	assert_int(hits[0]).is_equal(0)
	assert_array(rejected).contains(["payload too large"])
