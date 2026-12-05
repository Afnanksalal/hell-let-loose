extends GdUnitTestSuite
## Host and clients in one process on 127.0.0.1: join, authority, replication, phases, scores.


func _rig(client_count: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(client_count)
	return rig


func _good_log(count: int, weight: float = 1.0) -> Array:
	var entries: Array = []
	for i in count:
		entries.append({"t": 0.5 * i, "w": weight})
	return entries


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func test_join_assigns_names_and_distinct_colors() -> void:
	var rig := _rig(2)
	assert_bool(await rig.connect_all()).is_true()
	var seen: Dictionary = {}
	for net: HllNet in [rig.host_net, rig.client_nets[0], rig.client_nets[1]]:
		assert_int(net.peers.size()).is_equal(3)
		for id: int in net.peers:
			seen[net.peers[id]["color"]] = true
	assert_int(seen.size()).is_equal(3)
	assert_str(rig.host_net.peers[1]["name"]).is_equal("Hosty")
	assert_bool(rig.client_nets[0].peers.has(rig.client_nets[0].local_id())).is_true()


func test_bad_requests_are_rejected_and_good_ones_broadcast() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client: HllNet = rig.client_nets[0]
	var rejected: Array = []
	var events: Array = []
	client.action_rejected.connect(
		func(kind: StringName, reason: String) -> void: rejected.append([kind, reason])
	)
	client.state_event.connect(func(kind: StringName, _p: Dictionary) -> void: events.append(kind))
	rig.host_net.register_handler(
		&"eat_cookie",
		func(_sender: int, payload: Dictionary) -> bool: return int(payload.get("count", 0)) == 1
	)
	client.request_action(&"nope", {})
	client.request_action(&"eat_cookie", {"count": 99})
	# A raw malformed call, as a modified client could send.
	client.rpc_id(1, "_srv_request", 5, "not a dictionary", 900)
	assert_bool(await rig.wait_until(func() -> bool: return rejected.size() >= 3)).is_true()
	assert_array(events).is_empty()
	client.request_action(&"eat_cookie", {"count": 1})
	assert_bool(await rig.wait_until(func() -> bool: return events.has(&"eat_cookie"))).is_true()


func test_quality_diffs_replicate_and_late_joiner_gets_snapshot() -> void:
	var rig := _rig(1)
	var campaign := CampaignState.new()
	campaign.set_q(&"suspicion", 10)
	rig.host_net.set_campaign(campaign)
	assert_bool(await rig.connect_all()).is_true()
	var client: HllNet = rig.client_nets[0]
	assert_int(client.state.get_q(&"suspicion")).is_equal(10)
	campaign.set_q(&"suspicion", 40)
	campaign.set_q(&"has_flashlight", true)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return client.state.get_q(&"suspicion") == 40)
		)
		. is_true()
	)
	assert_bool(client.state.has_flag(&"has_flashlight")).is_true()
	var late := rig.add_client("Late")
	assert_int(late.join("127.0.0.1", rig.port)).is_equal(OK)
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return late.state.get_q(&"suspicion") == 40)
		)
		. is_true()
	)


func test_phase_advances_when_everyone_is_ready() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var client_session: HllSession = rig.client_sessions[0]
	var client: HllNet = rig.client_nets[0]
	var phases: Array = []
	client_session.phase_changed.connect(func(p: Phase.Id) -> void: phases.append(p))
	rig.host_session.start()
	assert_bool(await rig.wait_until(func() -> bool: return phases.size() >= 1)).is_true()
	rig.host_net.set_ready(true)
	await rig.wait_frames(10)
	assert_int(rig.host_session.phase).is_equal(Phase.Id.DAY)
	client.set_ready(true)
	assert_bool(await rig.wait_until(func() -> bool: return phases.has(Phase.Id.BEDTIME))).is_true()
	assert_int(rig.host_session.phase).is_equal(Phase.Id.BEDTIME)
	assert_bool(rig.host_net.all_ready()).is_false()
	# Walk the rest of the loop: the day index rises when RESULT wraps to DAY.
	for i in 4:
		rig.host_session.advance()
	assert_int(rig.host_session.phase).is_equal(Phase.Id.DAY)
	assert_bool(await rig.wait_until(func() -> bool: return client.state.day_index == 1)).is_true()


func test_validate_score_rules() -> void:
	assert_str(HllSession.validate_score(4, 1.0, _good_log(4))).is_empty()
	assert_str(HllSession.validate_score(4, 0.5, _good_log(4, 0.5))).is_empty()
	assert_str(HllSession.validate_score(4, 1.0, _good_log(3))).contains("length")
	assert_str(HllSession.validate_score(4, 0.5, _good_log(4))).contains("match")
	assert_str(HllSession.validate_score(4, 1.0, _good_log(4, 0.97))).is_empty()
	assert_str(HllSession.validate_score(4, 1.5, _good_log(4))).contains("range")
	assert_str(HllSession.validate_score(4, "1.0", _good_log(4))).contains("number")
	var negative := _good_log(4)
	negative[0]["t"] = -0.1
	assert_str(HllSession.validate_score(4, 1.0, negative)).contains("negative")
	var unordered := _good_log(4)
	unordered[2]["t"] = 0.1
	assert_str(HllSession.validate_score(4, 1.0, unordered)).contains("increase")
	var junk: Array = [1, 2, 3, 4]
	assert_str(HllSession.validate_score(4, 1.0, junk)).contains("malformed")
	assert_str(HllSession.validate_score(0, 0.0, [])).is_empty()


func test_scores_are_checked_and_dropped_client_auto_scores() -> void:
	var rig := _rig(2)
	assert_bool(await rig.connect_all()).is_true()
	var session: HllSession = rig.host_session
	var rejected: Array = []
	var resolved: Array = []
	session.score_rejected.connect(
		func(_t: int, _p: int, reason: String) -> void: rejected.append(reason)
	)
	session.turn_resolved.connect(
		func(_t: int, scores: Dictionary) -> void: resolved.append(scores)
	)
	assert_bool(session.begin_turn(7, 4)).is_true()
	assert_bool(session.begin_turn(7, 4)).is_false()
	var cheater: HllSession = rig.client_sessions[0]
	var cheater_id: int = rig.client_nets[0].local_id()
	var dropper_id: int = rig.client_nets[1].local_id()
	# Wrong length: refused, and the cheater may still send an honest log afterwards.
	cheater.submit_score(7, 1.0, _good_log(9))
	assert_bool(await rig.wait_until(func() -> bool: return rejected.size() == 1)).is_true()
	cheater.submit_score(7, 0.5, _good_log(4, 0.5))
	rig.host_session.submit_score(7, 1.0, _good_log(4))
	(
		assert_bool(await rig.wait_until(func() -> bool: return session.scores_for(7).size() == 2))
		. is_true()
	)
	assert_float(session.scores_for(7)[cheater_id]).is_equal_approx(0.5, 0.001)
	assert_array(resolved).is_empty()
	# The third peer leaves mid-turn: it scores AUTO_SCORE and the turn closes.
	rig.client_nets[1].leave()
	assert_bool(await rig.wait_until(func() -> bool: return resolved.size() == 1)).is_true()
	assert_float(resolved[0][dropper_id]).is_equal_approx(HllSession.AUTO_SCORE, 0.001)


func test_host_loss_returns_clients_to_lobby() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var messages: Array = []
	rig.client_sessions[0].returned_to_lobby.connect(
		func(text: String) -> void: messages.append(text)
	)
	rig.host_net.leave()
	assert_bool(await rig.wait_until(func() -> bool: return messages.size() == 1, 8.0)).is_true()
	assert_str(messages[0]).is_equal(HllSession.HOST_LOST_MESSAGE)
	assert_int(rig.client_nets[0].mode).is_equal(HllNet.Mode.OFFLINE)
