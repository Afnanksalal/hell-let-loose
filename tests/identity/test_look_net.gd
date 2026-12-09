extends GdUnitTestSuite
## Looks over a real loopback connection: clients send part ids, the host checks them
## against its registry, and teammates are drawn from the ids the host kept.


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


func _connected(clients: int, looks: Array = []) -> HllTestRig:
	var rig := _rig(clients)
	for i in looks.size():
		rig.client_nets[i].local_look = (looks[i] as HllLook).to_wire()
	assert_bool(await rig.connect_all()).is_true()
	return rig


## Presents `look` the way the lobby does: remember it, then ask the host to keep it.
func _present(net: HllNet, look: HllLook) -> bool:
	net.local_look = look.to_wire()
	return net.request_action(HllNet.LOOK_KIND, net.local_look)


func _look_in(entry: Dictionary) -> HllLook:
	return HllLook.parse(entry["look"]).look


func _refusals(net: HllNet) -> Array[String]:
	var out: Array[String] = []
	net.join_refused.connect(func(reason: String) -> void: out.append(reason))
	return out


func _rejections(net: HllNet) -> Array[String]:
	var out: Array[String] = []
	net.action_rejected.connect(
		func(kind: StringName, reason: String) -> void:
			if kind == &"look":
				out.append(reason)
	)
	return out


# --- joining ------------------------------------------------------------------------


func test_a_client_look_reaches_the_host_and_every_other_client_as_ids() -> void:
	var mine := HllLook.default_look().with_part(&"hair", &"hair_tuft_2").with_part(
		&"headwear", &"hat_bow"
	)
	var theirs := HllLook.default_look().with_part(&"body", &"body_chunky").with_color(&"skin", 3)
	var rig := await _connected(2, [mine, theirs])
	var a_id: int = rig.client_nets[0].local_id()
	var b_id: int = rig.client_nets[1].local_id()
	assert_bool(_look_in(rig.host_net.peers[a_id]).equals(mine)).is_true()
	assert_bool(_look_in(rig.host_net.peers[b_id]).equals(theirs)).is_true()
	for net: HllNet in rig.client_nets:
		assert_bool(_look_in(net.peers[a_id]).equals(mine)).is_true()
		assert_bool(_look_in(net.peers[b_id]).equals(theirs)).is_true()
	var wire := var_to_str(rig.host_net.peers)
	assert_bool(wire.contains("hat_bow")).is_true()
	assert_bool(wire.contains(".png")).is_false()
	assert_bool(wire.contains("res://")).is_false()


func test_the_host_look_is_in_the_peer_list_too() -> void:
	var rig := _rig(1)
	rig.host_net.local_look = HllLook.default_look().with_part(&"hair", &"hair_tuft_3").to_wire()
	assert_bool(await rig.connect_all()).is_true()
	assert_str(_look_in(rig.client_nets[0].peers[HllNet.HOST_ID]).part_id(&"hair")).is_equal(
		"hair_tuft_3"
	)


func test_a_look_with_an_unknown_part_id_is_refused_and_the_player_does_not_join() -> void:
	var rig := _rig(1)
	var refusals := _refusals(rig.client_nets[0])
	rig.client_nets[0].local_look = (
		HllLook.default_look().with_part(&"hair", &"hair_nobody_has").to_wire()
	)
	assert_int(rig.start_host()).is_equal(OK)
	assert_int(rig.join_client(0)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).contains("hair_nobody_has")
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.client_nets[0].mode == HllNet.Mode.OFFLINE
			)
		)
		. is_true()
	)
	assert_int(rig.host_net.peers.size()).is_equal(1)
	assert_array(rig.host_net.roster.ids()).is_equal([1])


func test_a_look_whose_parts_do_not_fit_is_refused_with_the_reason() -> void:
	var rig := _rig(1)
	var refusals := _refusals(rig.client_nets[0])
	rig.client_nets[0].local_look = (
		HllLook
		. default_look()
		. with_part(&"hair", &"hair_tuft_1")
		. with_part(&"headwear", &"hat_dino")
		. to_wire()
	)
	assert_int(rig.start_host()).is_equal(OK)
	assert_int(rig.join_client(0)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).contains("covers all hair")
	assert_int(rig.host_net.peers.size()).is_equal(1)


func test_after_a_refusal_the_same_player_can_join_with_a_good_look() -> void:
	var rig := _rig(1)
	var net := rig.client_nets[0]
	var refusals := _refusals(net)
	net.local_look = HllLook.default_look().with_part(&"headwear", &"hat_bow").to_wire()
	assert_int(rig.start_host()).is_equal(OK)
	assert_int(rig.join_client(0)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	(
		assert_bool(await rig.wait_until(func() -> bool: return net.mode == HllNet.Mode.OFFLINE))
		. is_true()
	)
	net.local_look = (
		HllLook
		. default_look()
		. with_part(&"hair", &"hair_tuft_1")
		. with_part(&"headwear", &"hat_bow")
		. to_wire()
	)
	assert_int(rig.join_client(0)).is_equal(OK)
	(
		assert_bool(await rig.wait_until(func() -> bool: return rig.host_net.peers.size() == 2))
		. is_true()
	)


func test_an_older_client_that_sends_onesie_and_skin_still_joins() -> void:
	var rig := await _connected(1)
	var late := rig.add_client("Old")
	late.local_look = {"onesie": 6, "skin": 3}
	assert_int(late.join("127.0.0.1", rig.port)).is_equal(OK)
	(
		assert_bool(await rig.wait_until(func() -> bool: return rig.host_net.peers.size() == 3))
		. is_true()
	)
	var entry: Dictionary = rig.host_net.peers[late.local_id()]
	assert_int(_look_in(entry).colors[&"clothing"]).is_equal(6)
	assert_int(_look_in(entry).colors[&"skin"]).is_equal(3)
	assert_bool(entry.has("onesie")).is_false()
	assert_bool(entry.has("skin")).is_false()
	assert_str(_look_in(entry).part_id(&"body")).is_equal("body_baby")


func test_a_client_of_another_protocol_version_is_turned_away_before_its_look_matters() -> void:
	var rig := _rig(1)
	var refusals := _refusals(rig.client_nets[0])
	rig.client_nets[0].protocol_version = HllNet.PROTOCOL_VERSION - 1
	assert_int(rig.start_host()).is_equal(OK)
	assert_int(rig.join_client(0)).is_equal(OK)
	assert_bool(await rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).contains("different version")


# --- changing a look in the lobby ---------------------------------------------------


func test_a_valid_change_reaches_the_host_and_the_other_clients() -> void:
	var rig := await _connected(2)
	var change := HllLook.default_look().with_part(&"hair", &"hair_tuft_3").with_color(&"hair", 2)
	assert_bool(_present(rig.client_nets[0], change)).is_true()
	var id: int = rig.client_nets[0].local_id()
	var seen := func() -> bool:
		return (
			_look_in(rig.host_net.peers[id]).equals(change)
			and _look_in(rig.client_nets[1].peers[id]).equals(change)
		)
	assert_bool(await rig.wait_until(seen)).is_true()
	assert_bool(_look_in(rig.client_nets[0].peers[id]).equals(change)).is_true()
	(
		assert_int(rig.host_net.roster.record(rig.host_net.pid_of(id))["look"]["parts"].size())
		. is_equal(4)
	)


func test_an_invalid_change_is_rejected_with_a_reason_and_the_old_look_stays() -> void:
	var rig := await _connected(1)
	var net := rig.client_nets[0]
	var id: int = net.local_id()
	var before := _look_in(rig.host_net.peers[id])
	var rejections := _rejections(net)
	_present(net, HllLook.default_look().with_part(&"headwear", &"hat_bow"))
	assert_bool(await rig.wait_until(func() -> bool: return rejections.size() == 1)).is_true()
	assert_str(rejections[0]).contains("bow needs hair")
	_present(net, HllLook.default_look().with_part(&"hair", &"hair_nobody_has"))
	assert_bool(await rig.wait_until(func() -> bool: return rejections.size() == 2)).is_true()
	assert_str(rejections[1]).contains("hair_nobody_has")
	await rig.wait_frames(5)
	assert_bool(_look_in(rig.host_net.peers[id]).equals(before)).is_true()
	# The next valid change still works.
	var good := HllLook.default_look().with_color(&"skin", 2)
	_present(net, good)
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return _look_in(rig.host_net.peers[id]).equals(good)
			)
		)
		. is_true()
	)


func test_the_host_can_change_its_own_look_and_is_checked_too() -> void:
	var rig := await _connected(1)
	var rejections := _rejections(rig.host_net)
	var mine := HllLook.default_look().with_part(&"face", &"face_sneaky")
	assert_bool(_present(rig.host_net, mine)).is_true()
	assert_bool(_look_in(rig.host_net.peers[HllNet.HOST_ID]).equals(mine)).is_true()
	var shown := func() -> bool:
		return _look_in(rig.client_nets[0].peers[HllNet.HOST_ID]).equals(mine)
	assert_bool(await rig.wait_until(shown)).is_true()
	(
		assert_bool(_present(rig.host_net, HllLook.default_look().with_part(&"face", &"face_gone")))
		. is_false()
	)
	assert_int(rejections.size()).is_equal(1)
	assert_bool(_look_in(rig.host_net.peers[HllNet.HOST_ID]).equals(mine)).is_true()


func test_a_look_cannot_change_once_the_game_has_started() -> void:
	var rig := await _connected(1)
	var id: int = rig.client_nets[0].local_id()
	var before := _look_in(rig.host_net.peers[id])
	rig.host_session.start()
	await rig.wait_frames(5)
	var rejections := _rejections(rig.client_nets[0])
	_present(rig.client_nets[0], HllLook.default_look().with_color(&"skin", 3))
	assert_bool(await rig.wait_until(func() -> bool: return rejections.size() == 1)).is_true()
	assert_str(rejections[0]).contains("already started")
	assert_bool(_look_in(rig.host_net.peers[id]).equals(before)).is_true()


func test_presenting_a_look_with_nobody_to_tell_says_so() -> void:
	var net: HllNet = auto_free(HllNet.new())
	assert_bool(_present(net, HllLook.default_look())).is_false()


func test_hostile_look_messages_leave_the_lobby_as_it_was() -> void:
	var rig := await _connected(1)
	var net := rig.client_nets[0]
	var id: int = net.local_id()
	var before := var_to_str(rig.host_net.peers)
	var rng := HllTestRng.new(HllFuzz.env_seed(66))
	for i in HllFuzz.env_iterations(60):
		var hostile: Variant = HllFuzz.mutate_variant(rng, HllLook.default_look().to_wire(), 0.6)
		if (
			HllLook.parse(hostile).ok()
			and HllIdentityFixture.shipped().check(HllLook.parse(hostile).look).ok()
		):
			continue
		net.rpc_id(1, "_srv_request", "look", hostile, i + 1)
	await rig.wait_frames(15)
	assert_str(var_to_str(rig.host_net.peers)).is_equal(before)
	assert_bool(rig.host_net.peers.has(id)).is_true()
	assert_int(net.mode).is_equal(HllNet.Mode.CLIENT)


func test_a_flood_of_look_changes_is_rate_limited_not_applied_unbounded() -> void:
	var rig := await _connected(1)
	var net := rig.client_nets[0]
	var id: int = net.local_id()
	var accepted_before: int = rig.host_net.rate.refused(id)
	for i in 200:
		net.rpc_id(
			1,
			"_srv_request",
			"look",
			HllLook.default_look().with_color(&"skin", i % 4).to_wire(),
			i + 1
		)
	await rig.wait_frames(20)
	(
		assert_bool(
			rig.host_net.rate.refused(id) > accepted_before or not rig.host_net.peers.has(id)
		)
		. is_true()
	)
	assert_int(rig.host_net.mode).is_equal(HllNet.Mode.HOST)


# --- reconnecting and the party -----------------------------------------------------


func test_a_player_who_reconnects_keeps_the_look_the_host_checked() -> void:
	var mine := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_color(&"clothing", 4)
	var rig := await _connected(1, [mine])
	rig.host_session.start()
	await rig.wait_frames(5)
	var client := rig.client_nets[0]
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
	assert_bool(_look_in(rig.host_net.peers[client.local_id()]).equals(mine)).is_true()
	assert_bool(_look_in(rig.host_net.roster.record(pid)).equals(mine)).is_true()


func test_the_party_carries_each_look_and_the_battle_colours_come_from_it() -> void:
	var a := HllLook.default_look().with_color(&"skin", 3).with_color(&"clothing", 5)
	var peers := {
		1: {"name": "A", "color": 5, "ready": false, "pid": 1, "look": a.to_wire()},
		2:
		{
			"name": "B",
			"color": 2,
			"ready": false,
			"pid": 2,
			"look": HllLook.default_look().to_wire()
		},
		3: {"name": "C", "color": 0, "ready": false, "pid": 3},
	}
	var squad: Dictionary = HllLoopRules.party_coop(peers)
	var party: Array = squad["party"]
	assert_int(party.size()).is_equal(3)
	assert_bool(HllLook.parse(party[0]["look"]).look.equals(a)).is_true()
	assert_int(party[0]["skin"]).is_equal(3)
	assert_int(party[0]["onesie"]).is_equal(5)
	assert_int(party[1]["onesie"]).is_equal(2)
	assert_bool(HllLook.parse(party[2]["look"]).look.equals(HllLook.default_look())).is_true()
