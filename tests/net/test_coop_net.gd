extends GdUnitTestSuite
## Host loss and the cheer hook over real sockets on 127.0.0.1.


func _rig(clients: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(clients)
	return rig


func _log(count: int, weight: float) -> Array:
	var entries: Array = []
	for i in count:
		entries.append({"t": 0.5 * i, "w": weight})
	return entries


func test_client_returns_to_lobby_with_a_message_when_the_host_quits() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var messages: Array[String] = []
	rig.client_sessions[0].returned_to_lobby.connect(func(m: String) -> void: messages.append(m))
	rig.host_net.leave()
	assert_bool(await rig.wait_until(func() -> bool: return messages.size() == 1)).is_true()
	assert_str(messages[0]).is_equal(HllSession.HOST_LOST_MESSAGE)
	assert_int(rig.client_nets[0].mode).is_not_equal(HllNet.Mode.CLIENT)


func test_helper_cheer_raises_front_line_scores_in_a_resolved_turn() -> void:
	var rig := _rig(3)
	assert_bool(await rig.connect_all()).is_true()
	var helpers := HllLoopRules.helper_ids(rig.host_net.peers)
	assert_int(helpers.size()).is_equal(1)
	var helper_id: int = helpers[0]
	rig.host_session.score_modifier = func(scores: Dictionary, perfect: Dictionary) -> void:
		HllLoopRules.apply_cheer(scores, perfect, helpers)
	var resolved: Array[Dictionary] = []
	rig.host_session.turn_resolved.connect(func(_t: int, s: Dictionary) -> void: resolved.append(s))
	assert_bool(rig.host_session.begin_turn(3, 4)).is_true()
	rig.host_session.submit_score(3, 0.5, _log(4, 0.5))
	for i in rig.client_sessions.size():
		var is_helper: bool = rig.client_nets[i].local_id() == helper_id
		rig.client_sessions[i].submit_score(
			3, 1.0 if is_helper else 0.5, _log(4, 1.0 if is_helper else 0.5)
		)
	assert_bool(await rig.wait_until(func() -> bool: return resolved.size() == 1)).is_true()
	for id: Variant in resolved[0]:
		var expected := 1.0 if int(id) == helper_id else 0.5 + HllLoopRules.CHEER_PER_HELPER
		assert_float(resolved[0][id]).is_equal_approx(expected, 0.001)
