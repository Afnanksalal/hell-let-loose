extends GdUnitTestSuite
## Host loss over real sockets on 127.0.0.1. The cheer is in test_net_battle_free.


func _rig(clients: int) -> HllTestRig:
	var rig: HllTestRig = auto_free(HllTestRig.new())
	add_child(rig)
	rig.build(clients)
	return rig


func test_client_returns_to_lobby_with_a_message_when_the_host_quits() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var messages: Array[String] = []
	rig.client_sessions[0].returned_to_lobby.connect(func(m: String) -> void: messages.append(m))
	rig.host_net.leave()
	assert_bool(await rig.wait_until(func() -> bool: return messages.size() == 1)).is_true()
	assert_str(messages[0]).is_equal(HllSession.HOST_LOST_MESSAGE)
	assert_int(rig.client_nets[0].mode).is_not_equal(HllNet.Mode.CLIENT)
