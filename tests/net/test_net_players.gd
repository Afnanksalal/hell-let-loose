extends GdUnitTestSuite
## Players, reconnects, lobby transitions and replication through the net, over real loopback
## sockets.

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


# ---------------------------------------------------------------- players and lobby


func test_player_ids_are_distinct_stable_and_start_at_the_host() -> void:
	var rig := await _connected(2)
	assert_int(rig.host_net.pid_of(HllNet.HOST_ID)).is_equal(1)
	var pids: Array[int] = []
	for net: HllNet in rig.client_nets:
		var pid: int = net.pid_of(net.local_id())
		pids.append(pid)
		assert_int(net.local_pid).is_equal(pid)
		assert_int(rig.host_net.roster.peer_of(pid)).is_equal(net.local_id())
	assert_array(pids).contains_exactly_in_any_order([2, 3])


func test_a_player_who_comes_back_with_its_token_gets_the_same_player_id() -> void:
	var rig := await _started(2)
	var client: HllNet = rig.client_nets[0]
	var pid: int = client.local_pid
	var old_peer: int = client.local_id()
	var returned: Array[int] = []
	rig.host_net.player_reconnected.connect(func(p: int, _peer: int) -> void: returned.append(p))
	client.leave(false)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return not rig.host_net.peers.has(old_peer))
		)
		. is_true()
	)
	assert_array(rig.host_net.roster.away_ids()).is_equal([pid])
	assert_int(client.reconnect()).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return returned.size() == 1)).is_true()
	assert_int(returned[0]).is_equal(pid)
	assert_int(client.local_pid).is_equal(pid)
	assert_array(rig.host_net.roster.away_ids()).is_empty()
	assert_int(rig.host_net.pid_of(client.local_id())).is_equal(pid)
	assert_bool(await rig.wait_until(func() -> bool: return client.peers.size() == 3)).is_true()


func test_a_request_resent_after_a_reconnect_runs_only_once() -> void:
	var rig := await _started(1)
	var hits := _counting(rig)
	var client: HllNet = rig.client_nets[0]
	client.request_action(KIND, {"n": 1})
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return hits[0] == 1 and client._pending.is_empty())
		)
		. is_true()
	)
	# The answer was lost on the way: the client still holds the request as unanswered.
	client._pending[1] = {"kind": KIND, "payload": {"n": 1}}
	var old_peer: int = client.local_id()
	client.leave(false)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return not rig.host_net.peers.has(old_peer))
		)
		. is_true()
	)
	client.reconnect()
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return rig.host_net.requests_replayed == 1)
		)
		. is_true()
	)
	assert_int(hits[0]).is_equal(1)
	assert_bool(await rig.wait_until(func() -> bool: return client._pending.is_empty())).is_true()


func test_a_player_past_the_grace_period_loses_its_slot_and_cannot_return() -> void:
	var rig := await _started(1)
	var clock := HllFakeClock.new()
	rig.host_net.now_msec = func() -> int: return clock.now_msec
	var client: HllNet = rig.client_nets[0]
	var pid: int = client.local_pid
	var old_peer: int = client.local_id()
	var forfeited: Array[int] = []
	rig.host_net.player_forfeited.connect(func(p: int) -> void: forfeited.append(p))
	client.leave(false)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return not rig.host_net.peers.has(old_peer))
		)
		. is_true()
	)
	clock.advance(HllNet.RECONNECT_GRACE_MSEC - 1)
	rig.host_net._host_tick()
	assert_array(forfeited).is_empty()
	clock.advance(1)
	rig.host_net._host_tick()
	assert_array(forfeited).is_equal([pid])
	assert_bool(rig.host_net.roster.has(pid)).is_false()
	var refusals: Array[String] = []
	client.join_refused.connect(func(reason: String) -> void: refusals.append(reason))
	client.reconnect()
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).is_equal("The game has already started.")


func test_a_player_who_drops_in_the_lobby_leaves_at_once() -> void:
	var rig := await _connected(1)
	var forfeited: Array[int] = []
	rig.host_net.player_forfeited.connect(func(p: int) -> void: forfeited.append(p))
	var pid: int = rig.client_nets[0].local_pid
	rig.client_nets[0].leave()
	assert_bool(await rig.wait_until(func() -> bool: return forfeited.size() == 1)).is_true()
	assert_int(forfeited[0]).is_equal(pid)
	assert_array(rig.host_net.roster.ids()).is_equal([1])


func test_a_new_player_is_turned_away_once_the_game_has_started() -> void:
	var rig := await _started(1)
	var late := rig.add_client("Late")
	var refusals: Array[String] = []
	late.join_refused.connect(func(reason: String) -> void: refusals.append(reason))
	assert_int(late.join("127.0.0.1", rig.port)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).is_equal("The game has already started.")
	(
		assert_bool(await rig.wait_until(func() -> bool: return late.mode == HllNet.Mode.OFFLINE))
		. is_true()
	)
	assert_int(rig.host_net.peers.size()).is_equal(2)


func test_a_late_player_may_join_when_the_host_allows_it() -> void:
	var rig := await _started(1)
	rig.host_net.allow_late_join = true
	var late := rig.add_client("Late")
	assert_int(late.join("127.0.0.1", rig.port)).is_equal(OK)
	(
		assert_bool(await rig.wait_until(func() -> bool: return rig.host_net.peers.size() == 3))
		. is_true()
	)
	assert_int(late.pid_of(late.local_id())).is_equal(3)


func test_a_client_on_another_protocol_version_is_refused() -> void:
	var rig := _rig(0)
	assert_int(rig.start_host()).is_equal(OK)
	var odd := rig.add_client("Odd")
	odd.protocol_version = 99
	var refusals: Array[String] = []
	odd.join_refused.connect(func(reason: String) -> void: refusals.append(reason))
	assert_int(odd.join("127.0.0.1", rig.port)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).contains("different version")
	assert_int(rig.host_net.peers.size()).is_equal(1)


func test_the_lobby_lets_the_host_start_only_when_the_others_are_ready_and_only_once() -> void:
	var rig := await _connected(1)
	var client: HllNet = rig.client_nets[0]
	assert_str(client.can_begin()).is_equal("Only the host can start the game.")
	assert_str(rig.host_net.can_begin()).is_equal("Everyone must be ready.")
	client.set_ready(true)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return rig.host_net.can_begin().is_empty())
		)
		. is_true()
	)
	rig.host_session.start()
	assert_str(rig.host_net.can_begin()).is_equal("The game has already started.")
	assert_str(rig.host_net.set_started(true)).is_not_empty()
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return client.lobby_state == HllNet.LobbyState.STARTED
			)
		)
		. is_true()
	)


func test_the_lobby_can_be_reopened_and_a_second_reopen_is_refused() -> void:
	var rig := await _started(1)
	assert_str(rig.host_net.set_started(false)).is_empty()
	assert_str(rig.host_net.set_started(false)).is_not_empty()
	assert_str(rig.client_nets[0].set_started(true)).is_equal("Only the host can change the lobby.")
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.client_nets[0].lobby_state == HllNet.LobbyState.OPEN
			)
		)
		. is_true()
	)


func test_a_ready_flag_that_is_not_a_boolean_is_refused_and_changes_nothing() -> void:
	var rig := await _connected(1)
	var client: HllNet = rig.client_nets[0]
	var reasons := _collect_rejections(client)
	client.rpc_id(1, "_srv_ready", "yes")
	client.rpc_id(1, "_srv_ready", 1)
	assert_bool(await rig.wait_until(func() -> bool: return reasons.size() == 2)).is_true()
	assert_bool(rig.host_net.peers[client.local_id()]["ready"]).is_false()
	client.set_ready(true)
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.host_net.peers[client.local_id()]["ready"]
			)
		)
		. is_true()
	)
	client.set_ready(true)
	await rig.wait_frames(5)
	assert_bool(rig.host_net.peers[client.local_id()]["ready"]).is_true()


func test_a_second_hello_from_a_known_peer_changes_nothing() -> void:
	var rig := await _connected(1)
	var client: HllNet = rig.client_nets[0]
	var before: Dictionary = rig.host_net.peers[client.local_id()].duplicate()
	client.rpc_id(
		1, "_srv_hello", "Impostor", {"onesie": 9, "skin": 9}, "", HllNet.PROTOCOL_VERSION
	)
	await rig.wait_frames(10)
	assert_dict(rig.host_net.peers[client.local_id()]).is_equal(before)


func test_looks_come_from_the_player_and_hostile_looks_fall_back_to_the_default() -> void:
	var rig := _rig(0)
	assert_int(rig.start_host()).is_equal(OK)
	var wants: Array = [
		{"onesie": 5, "skin": 2},
		{"onesie": 5, "skin": 3},
		{"onesie": 99, "skin": -1},
		{"onesie": "red", "skin": 2.5},
	]
	for i in wants.size():
		var net := rig.add_client("Kid%d" % i)
		net.local_look = wants[i]
		assert_int(rig.join_client(i)).is_equal(OK)
	(
		assert_bool(await rig.wait_until(func() -> bool: return rig.host_net.peers.size() == 5))
		. is_true()
	)
	var colors: Array = []
	for id: int in rig.host_net.peers:
		var entry: Dictionary = rig.host_net.peers[id]
		colors.append(entry["color"])
		var parsed := HllLook.parse(entry["look"])
		assert_bool(parsed.ok()).is_true()
		assert_int(parsed.look.colors[&"clothing"]).is_between(0, HllNetCodec.MAX_COLOR)
		assert_int(parsed.look.colors[&"skin"]).is_between(0, HllNetCodec.MAX_COLOR)
	var unique: Dictionary = {}
	for color: Variant in colors:
		unique[color] = true
	assert_int(unique.size()).is_equal(colors.size())
	var kid_a: Dictionary = rig.host_net.peers[rig.client_nets[0].local_id()]
	assert_int(_look_of(kid_a).colors[&"clothing"]).is_equal(5)
	assert_int(kid_a["color"]).is_equal(5)
	var kid_b: Dictionary = rig.host_net.peers[rig.client_nets[1].local_id()]
	assert_int(_look_of(kid_b).colors[&"clothing"]).is_equal(5)
	assert_int(kid_b["color"]).is_not_equal(5)
	var bad: Dictionary = rig.host_net.peers[rig.client_nets[2].local_id()]
	assert_int(_look_of(bad).colors[&"clothing"]).is_equal(0)
	assert_int(_look_of(bad).colors[&"skin"]).is_equal(0)


func _look_of(entry: Dictionary) -> HllLook:
	return HllLook.parse(entry["look"]).look


# ---------------------------------------------------------------- replication through the net


func test_flags_the_journal_and_the_day_replicate_and_deleted_flags_disappear() -> void:
	var rig := _rig(1)
	var campaign := CampaignState.new()
	campaign.set_q(&"cookies", 2)
	campaign.set_q(&"doomed", true)
	rig.host_net.set_campaign(campaign)
	assert_bool(await rig.connect_all()).is_true()
	var client: HllNet = rig.client_nets[0]
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return client.state.get_q(&"cookies") == 2)
		)
		. is_true()
	)
	campaign.qualities.erase(&"doomed")
	campaign.set_q(&"cookies", 3)
	campaign.day_index = 4
	campaign.log_event(&"story", &"first", {"choice": 1})
	(
		assert_bool(await rig.wait_until(func() -> bool: return client.state.journal.size() == 1))
		. is_true()
	)
	assert_int(client.state.get_q(&"cookies")).is_equal(3)
	assert_bool(client.state.qualities.has(&"doomed")).is_false()
	assert_int(client.state.day_index).is_equal(4)
	assert_str(String(client.state.journal[0]["id"])).is_equal("first")


func test_a_client_heals_a_flag_it_lost_through_the_beat() -> void:
	var rig := _rig(1)
	var campaign := CampaignState.new()
	campaign.set_q(&"cookies", 2)
	rig.host_net.set_campaign(campaign)
	assert_bool(await rig.connect_all()).is_true()
	var client: HllNet = rig.client_nets[0]
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return client.state.get_q(&"cookies") == 2)
		)
		. is_true()
	)
	var diverged: Array[String] = []
	client.divergence_detected.connect(
		func(_d: StringName, kind: String) -> void: diverged.append(kind)
	)
	client.replication.client.data(&"flags")["cookies"] = 77
	campaign.set_q(&"lamp", true)
	assert_bool(await rig.wait_until(func() -> bool: return not diverged.is_empty())).is_true()
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return client.replication.client.data(&"flags")["cookies"] == 2, 6.0
			)
		)
		. is_true()
	)


func test_a_host_event_with_hostile_data_is_dropped_and_a_good_one_still_arrives() -> void:
	var rig := await _connected(1)
	var client: HllNet = rig.client_nets[0]
	var seen: Array[StringName] = []
	client.state_event.connect(func(kind: StringName, _p: Dictionary) -> void: seen.append(kind))
	var deep: Variant = 1
	for i in 60:
		deep = [deep]
	var id: int = client.local_id()
	rig.host_net.rpc_id(id, "_cl_event", "bad_deep", {"d": deep})
	rig.host_net.rpc_id(id, "_cl_event", "bad_text", {"s": "x".repeat(5000)})
	rig.host_net.rpc_id(id, "_cl_event", "Bad Kind", {})
	rig.host_net.rpc_id(id, "_cl_event", "bad_payload", [1, 2])
	rig.host_net.broadcast_event(&"good_one", {"n": 1})
	assert_bool(await rig.wait_until(func() -> bool: return seen.has(&"good_one"))).is_true()
	assert_array(seen).is_equal([&"good_one"])
