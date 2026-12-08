extends GdUnitTestSuite
## The battle's free actions over real sockets: a helper's cheer, a seat's warm bottle, and
## a seat whose player is gone. The host runs the engine; clients only send hit logs.

var _clock: HllFakeClock
var _rig: HllTestRig
var _engine: HllBattleEngine
var _host: HllNetBattle
var _clients: Array[HllNetBattle] = []


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


## `clients` players plus the host; the first `seated` clients have a seat, the rest help.
func _battle(clients: int, seated: int) -> void:
	_clock = HllFakeClock.new()
	_rig = auto_free(HllTestRig.new())
	add_child(_rig)
	_rig.build(clients)
	assert_bool(await _rig.connect_all()).is_true()
	var now := func() -> int: return _clock.now_msec
	_host = HllNetBattle.new(_rig.host_net, now)
	assert_str(_host.attach()).is_empty()
	_clients = []
	for net: HllNet in _rig.client_nets:
		var side := HllNetBattle.new(net, now)
		assert_str(side.attach()).is_empty()
		_clients.append(side)
	HllNetFixture.to_night(_rig)
	await _rig.wait_frames(3)
	_engine = HllBattleFixture.engine(5, seated + 1)
	var seats: Dictionary = {1: HllNetFixture.seat(0)}
	for i in seated:
		seats[_rig.client_nets[i].local_pid] = HllNetFixture.seat(i + 1)
	assert_str(_host.begin(_engine, seats, &"night_free")).is_empty()
	_clock.now_msec = _engine.round_started_msec + 5000


func _honest(weight: float = 1.0) -> Array:
	return HllNetFixture.hits_for(HllNetFixture.chart(_engine), weight)


func _defense_hits(weight: float) -> Array:
	var defense := HllBattleView.defense_move(
		_engine.intent.to_dict(), HllBattleData.enemy(_engine.enemy_id)
	)
	return HllNetFixture.hits_for(HllBattleData.chart_for(defense, _engine.round_number), weight)


func _act(side: HllNetBattle, hits: Array) -> bool:
	return side.request_act(_engine.round_number, HllNetFixture.MOVE, HllNetFixture.ENEMY, hits)


func _accepted_amount(actor: StringName) -> int:
	for event in _engine.event_log:
		if event["type"] == &"action_accepted" and event["actor"] == actor:
			return int(event["amount"])
	return -1


func _refusals(net: HllNet) -> Array[String]:
	var reasons: Array[String] = []
	net.action_rejected.connect(
		func(_k: StringName, reason: String) -> void: reasons.append(reason)
	)
	return reasons


# ---------------------------------------------------------------- the helper's cheer


func test_a_helpers_perfect_notes_lift_the_accuracy_of_the_fighters() -> void:
	await _battle(2, 1)
	_host.cheer_modifier = func(accuracy: float, perfect: Dictionary) -> float:
		var scores := {&"seat": accuracy}
		HllLoopRules.apply_cheer(scores, perfect, perfect.keys())
		return scores[&"seat"]
	var helper := _clients[1]
	assert_bool(helper.request_cheer(_engine.round_number, _defense_hits(1.0))).is_true()
	await _rig.wait_frames(4)
	_act(_host, _honest(0.5))
	var expected := roundi((0.5 + HllLoopRules.CHEER_PER_HELPER) * 100.0)
	assert_int(_accepted_amount(HllNetFixture.seat(0))).is_equal(expected)


func test_without_perfect_notes_a_cheer_changes_nothing() -> void:
	await _battle(2, 1)
	_host.cheer_modifier = func(accuracy: float, perfect: Dictionary) -> float:
		var scores := {&"seat": accuracy}
		HllLoopRules.apply_cheer(scores, perfect, perfect.keys())
		return scores[&"seat"]
	_clients[1].request_cheer(_engine.round_number, _defense_hits(0.5))
	await _rig.wait_frames(4)
	_act(_host, _honest(0.5))
	assert_int(_accepted_amount(HllNetFixture.seat(0))).is_equal(50)


func test_a_fighter_cannot_cheer_and_a_helper_cheers_once_a_round() -> void:
	await _battle(2, 1)
	var fighter_refusals := _refusals(_rig.client_nets[0])
	_clients[0].request_cheer(_engine.round_number, _defense_hits(1.0))
	(
		assert_bool(await _rig.wait_until(func() -> bool: return not fighter_refusals.is_empty()))
		. is_true()
	)
	assert_str(fighter_refusals[0]).contains("does not cheer")
	var helper_refusals := _refusals(_rig.client_nets[1])
	_clients[1].request_cheer(_engine.round_number, _defense_hits(1.0))
	_clients[1].request_cheer(_engine.round_number, _defense_hits(1.0))
	(
		assert_bool(await _rig.wait_until(func() -> bool: return not helper_refusals.is_empty()))
		. is_true()
	)
	assert_str(helper_refusals[0]).is_equal(String(HllBattleEngine.REJECT_DUPLICATE))


func test_a_forged_cheer_log_is_refused() -> void:
	await _battle(2, 1)
	var refusals := _refusals(_rig.client_nets[1])
	_clients[1].request_cheer(_engine.round_number, [{"t": 0.0, "w": 1.0}])
	assert_bool(await _rig.wait_until(func() -> bool: return not refusals.is_empty())).is_true()
	assert_dict(_host._cheer_this_round()).is_empty()


# ---------------------------------------------------------------- the warm bottle


func test_a_seat_wakes_a_downed_friend_with_its_bottle_once() -> void:
	await _battle(1, 1)
	var ledger := HllBattleItems.new_ledger()
	var seats: Array[StringName] = [HllNetFixture.seat(0), HllNetFixture.seat(1)]
	assert_array(HllBattleItems.restock(ledger, seats, 0)).is_empty()
	_host.items = ledger
	var friend := _engine.fighter(HllNetFixture.seat(0))
	friend.hp = 0
	friend.downed = true
	var bottle := HllBattleItems.bottle_of(ledger, HllNetFixture.seat(1))
	assert_bool(_clients[0].request_bottle(_engine.round_number, HllNetFixture.seat(0))).is_true()
	assert_bool(await _rig.wait_until(func() -> bool: return not friend.downed)).is_true()
	assert_bool(ledger.is_gone(bottle)).is_true()
	# A second bottle request has no bottle to spend.
	var refusals := _refusals(_rig.client_nets[0])
	friend.downed = true
	_clients[0].request_bottle(_engine.round_number, HllNetFixture.seat(0))
	assert_bool(await _rig.wait_until(func() -> bool: return not refusals.is_empty())).is_true()
	assert_bool(friend.downed).is_true()


func test_a_bottle_is_refused_after_the_seat_acted_and_without_items() -> void:
	await _battle(1, 1)
	var refusals := _refusals(_rig.client_nets[0])
	_clients[0].request_bottle(_engine.round_number, HllNetFixture.seat(0))
	assert_bool(await _rig.wait_until(func() -> bool: return refusals.size() == 1)).is_true()
	assert_str(refusals[0]).contains("no items")
	_host.items = HllBattleItems.new_ledger()
	HllBattleItems.restock(_host.items, [HllNetFixture.seat(1)], 0)
	_act(_clients[0], _honest())
	await _rig.wait_frames(4)
	_clients[0].request_bottle(_engine.round_number, HllNetFixture.seat(0))
	assert_bool(await _rig.wait_until(func() -> bool: return refusals.size() == 2)).is_true()
	assert_str(refusals[1]).contains("already acted")


# ---------------------------------------------------------------- a player who left


func test_a_seat_whose_player_left_stops_holding_the_round() -> void:
	await _battle(1, 1)
	_act(_host, _honest())
	_rig.client_nets[0].leave()
	(
		assert_bool(await _rig.wait_until(func() -> bool: return _rig.host_net.peers.size() == 1))
		. is_true()
	)
	_host.tick()
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number == 2)).is_true()


func test_the_outcome_is_applied_to_the_campaign_once() -> void:
	await _battle(1, 1)
	var outcomes: Array[StringName] = []
	_host.finished.connect(func(outcome: StringName) -> void: outcomes.append(outcome))
	_engine.fighter(_engine.enemy_id).hp = 1
	_act(_host, _honest())
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return _host.is_done())).is_true()
	_host.tick()
	_host.tick()
	assert_array(outcomes).is_equal([&"won"])
	assert_bool(_rig.host_net.state.has_flag(&"battle_rewarded_night_free")).is_true()
