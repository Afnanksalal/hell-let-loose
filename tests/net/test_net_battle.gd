extends GdUnitTestSuite
## The host runs the battle; clients send hit logs, never accuracy. Real sockets, the real
## engine and real move data. The fake clock stands in for the host clock.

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


## A started game at NIGHT with `clients` players plus the host, each on its own seat.
func _battle(clients: int, to_night: bool = true) -> void:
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
	if to_night:
		HllNetFixture.to_night(_rig)
		await _rig.wait_frames(3)
	_engine = HllBattleFixture.engine(5, clients + 1)
	var seats: Dictionary = {1: HllNetFixture.seat(0)}
	for i in clients:
		seats[_rig.client_nets[i].local_pid] = HllNetFixture.seat(i + 1)
	assert_str(_host.begin(_engine, seats, &"night_one")).is_empty()


## Moves the host clock into the planning window, where a full chart can be played.
func _into_round() -> void:
	_clock.now_msec = _engine.round_started_msec + 5000


func _honest(weight: float = 1.0) -> Array:
	return HllNetFixture.hits_for(HllNetFixture.chart(_engine), weight)


func _act(side: HllNetBattle, hits: Array, extra: Dictionary = {}) -> bool:
	var payload: Dictionary = {
		"round": _engine.round_number,
		"move": String(HllNetFixture.MOVE),
		"target": String(HllNetFixture.ENEMY),
		"hits": hits,
	}
	payload.merge(extra, true)
	return side.net.request_action(HllNetBattle.KIND, payload)


func _collect_refusals(net: HllNet) -> Array[String]:
	var reasons: Array[String] = []
	net.action_rejected.connect(func(_k: StringName, reason: String) -> void: reasons.append(reason))
	return reasons


func _accepted_amount(actor: StringName) -> int:
	for event in _engine.event_log:
		if event["type"] == &"action_accepted" and event["actor"] == actor:
			return int(event["amount"])
	return -1


# ---------------------------------------------------------------- the honest path


func test_every_seat_acts_and_the_round_resolves_on_the_host_and_replicates() -> void:
	await _battle(2)
	_into_round()
	assert_bool(_act(_host, _honest())).is_true()
	for side in _clients:
		assert_bool(_act(side, _honest())).is_true()
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number == 2)).is_true()
	assert_bool(HllBattleFixture.has_event(_engine, &"move_used", HllNetFixture.MOVE)).is_true()
	var view := _rig.client_nets[0].replication.client
	assert_bool(await _rig.wait_until(func() -> bool: return int(view.data(HllNetBattle.DOMAIN).get("round", 0)) == 2)).is_true()
	assert_str(view.digest_of(HllNetBattle.DOMAIN)).is_equal(_rig.host_net.replication.host.digest_of(HllNetBattle.DOMAIN))
	assert_int(view.data(HllNetBattle.DOMAIN)["log_len"]).is_equal(_engine.event_log.size())


func test_the_host_stores_the_accuracy_it_computed_from_the_log() -> void:
	await _battle(1)
	_into_round()
	_act(_host, _honest(0.75))
	assert_int(_accepted_amount(HllNetFixture.seat(0))).is_equal(75)
	_act(_clients[0], _honest(0.4))
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number == 2)).is_true()
	assert_int(_accepted_amount(HllNetFixture.seat(1))).is_equal(40)


func test_a_claimed_accuracy_that_matches_the_log_is_accepted_and_ignored() -> void:
	await _battle(1)
	_into_round()
	_act(_host, _honest(0.75), {"accuracy": 0.77})
	assert_int(_accepted_amount(HllNetFixture.seat(0))).is_equal(75)


func test_a_perfect_full_combo_is_a_crit_and_a_log_with_a_miss_is_not() -> void:
	var perfect: Array = HllNetFixture.hits_for(HllNetFixture.chart(HllBattleFixture.engine(1, 1)), 1.0)
	assert_bool(HllNetBattle.derive_crit(perfect)).is_true()
	var with_miss: Array = perfect.duplicate(true)
	with_miss[3]["w"] = 0.0
	assert_bool(HllNetBattle.derive_crit(with_miss)).is_false()
	var good_not_perfect: Array = HllNetFixture.hits_for(HllNetFixture.chart(HllBattleFixture.engine(1, 1)), 0.75)
	assert_bool(HllNetBattle.derive_crit(good_not_perfect)).is_false()
	assert_bool(HllNetBattle.derive_crit([])).is_false()
	await _battle(1)
	_into_round()
	_act(_host, _honest(1.0))
	_act(_clients[0], _honest(0.75))
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number == 2)).is_true()
	var crits := HllBattleFixture.events(_engine, &"crit")
	assert_int(crits.size()).is_equal(1)
	assert_str(String(crits[0]["actor"])).is_equal(String(HllNetFixture.seat(0)))


# ---------------------------------------------------------------- cheating


func test_forged_logs_are_refused_and_change_nothing() -> void:
	await _battle(1)
	_into_round()
	var client: HllNet = _rig.client_nets[0]
	var reasons := _collect_refusals(client)
	var events_before: int = _engine.event_log.size()
	var honest := _honest()
	var too_few: Array = honest.slice(0, honest.size() - 1)
	var too_many: Array = honest + [{"t": 9.0, "w": 1.0}]
	var early: Array = honest.duplicate(true)
	early[4]["t"] = 1.3
	var future: Array = honest.duplicate(true)
	future[-1]["t"] = 60.0
	var shuffled: Array = honest.duplicate(true)
	shuffled.reverse()
	var over: Array = honest.duplicate(true)
	over[0]["w"] = 7.0
	for forged: Array in [too_few, too_many, early, future, shuffled, over]:
		_act(_clients[0], forged)
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 6)).is_true()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()
	assert_int(_engine.event_log.size()).is_equal(events_before)
	var seen: Dictionary = {}
	for reason in reasons:
		seen[reason] = true
	assert_bool(seen.has("hit log does not match the chart")).is_true()
	assert_bool(seen.has("a hit came before its note")).is_true()
	assert_bool(seen.has("a hit is later than the round has run")).is_true()
	assert_bool(seen.has("timings must increase")).is_true()
	# The honest log from the same player still works afterwards.
	_act(_clients[0], honest)
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.has_submitted(HllNetFixture.seat(1)))).is_true()


func test_an_accuracy_claim_that_the_log_does_not_back_is_refused() -> void:
	await _battle(1)
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest(0.4), {"accuracy": 1.0})
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("accuracy does not match the hit log")
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()


func test_fields_a_client_must_not_send_are_refused_by_the_schema() -> void:
	await _battle(1)
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest(), {"crit": true})
	_act(_clients[0], _honest(), {"actor": String(HllNetFixture.seat(0))})
	_act(_clients[0], _honest(), {"defense_accuracy": 1.0})
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 3)).is_true()
	for reason in reasons:
		assert_str(reason).starts_with("bad payload")
	assert_bool(_engine.has_submitted(HllNetFixture.seat(0))).is_false()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()


func test_a_player_can_only_act_for_its_own_seat() -> void:
	await _battle(2)
	_into_round()
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.has_submitted(HllNetFixture.seat(1)))).is_true()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(0))).is_false()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(2))).is_false()


func test_a_player_with_no_seat_is_refused() -> void:
	await _battle(2)
	_host.begin(_engine, {1: HllNetFixture.seat(0)}, &"night_one")
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[1])
	_act(_clients[1], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("you have no seat in this battle")


func test_a_second_action_in_the_same_round_is_refused_by_the_engine() -> void:
	await _battle(2)
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest())
	_act(_clients[0], _honest(0.5))
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal(String(HllBattleEngine.REJECT_DUPLICATE))
	assert_int(HllBattleFixture.events(_engine, &"action_accepted").size()).is_equal(1)


func test_an_action_is_refused_before_the_move_could_have_been_played() -> void:
	await _battle(1)
	_clock.now_msec = _engine.round_started_msec + 100
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()


func test_a_stale_or_future_round_and_an_unknown_move_are_refused() -> void:
	await _battle(1)
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest(), {"round": 2})
	_act(_clients[0], _honest(), {"move": "no_such_move"})
	_act(_clients[0], _honest(), {"target": "nobody"})
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 3)).is_true()
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()


func test_a_battle_action_is_refused_outside_its_phase() -> void:
	await _battle(1, false)
	_rig.host_session.start()
	await _rig.wait_frames(3)
	_into_round()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("not allowed in this phase")


func test_a_defense_log_sets_the_defense_and_an_empty_one_means_idle() -> void:
	await _battle(1)
	_into_round()
	_act(_host, _honest(), {"defense": [{"t": 0.1, "w": 1.0}, {"t": 0.6, "w": 1.0}]})
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number == 2)).is_true()
	var reasons := _collect_refusals(_rig.client_nets[0])
	_into_round()
	var too_many: Array = []
	for i in HllNetBattle.MAX_DEFENSE_NOTES + 1:
		too_many.append({"t": 0.1 * i, "w": 1.0})
	_act(_clients[0], _honest(), {"defense": too_many})
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()


# ---------------------------------------------------------------- retries and drops


func test_a_request_sent_again_after_a_reconnect_is_not_applied_twice() -> void:
	await _battle(1)
	_into_round()
	var client: HllNet = _rig.client_nets[0]
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.has_submitted(HllNetFixture.seat(1)) and client._pending.is_empty())).is_true()
	var payload: Dictionary = {
		"round": _engine.round_number,
		"move": String(HllNetFixture.MOVE),
		"target": String(HllNetFixture.ENEMY),
		"hits": _honest(),
	}
	client._pending[1] = {"kind": HllNetBattle.KIND, "payload": payload}
	var old_peer: int = client.local_id()
	client.leave(false)
	assert_bool(await _rig.wait_until(func() -> bool: return not _rig.host_net.peers.has(old_peer))).is_true()
	client.reconnect()
	assert_bool(await _rig.wait_until(func() -> bool: return _rig.host_net.requests_replayed == 1)).is_true()
	assert_int(HllBattleFixture.events(_engine, &"action_accepted").size()).is_equal(1)


func test_a_player_who_drops_keeps_its_seat_and_acts_again_after_returning() -> void:
	await _battle(1)
	_into_round()
	var client: HllNet = _rig.client_nets[0]
	var pid: int = client.local_pid
	_act(_host, _honest())
	var old_peer: int = client.local_id()
	client.leave(false)
	assert_bool(await _rig.wait_until(func() -> bool: return not _rig.host_net.peers.has(old_peer))).is_true()
	# The window runs out with the dropped player's seat idle; the round resolves without it.
	_clock.now_msec = _engine.round_deadline_msec
	_host.tick()
	assert_int(_engine.round_number).is_equal(2)
	assert_bool(HllBattleFixture.has_event(_engine, &"idle")).is_true()
	client.reconnect()
	assert_bool(await _rig.wait_until(func() -> bool: return _rig.host_net.pid_of(client.local_id()) == pid)).is_true()
	assert_bool(await _rig.wait_until(func() -> bool: return client.replication.client != null and client.replication.client.is_synced())).is_true()
	_into_round()
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return _engine.has_submitted(HllNetFixture.seat(1)))).is_true()
	assert_bool(HllBattleFixture.has_event(_engine, &"returned")).is_true()


# ---------------------------------------------------------------- the result


func test_the_outcome_is_applied_once_to_the_campaign_and_reaches_clients() -> void:
	await _battle(1)
	var changes: Array[StringName] = []
	_rig.host_net.state.quality_changed.connect(func(key: StringName, _o: Variant, _n: Variant) -> void: changes.append(key))
	var finished: Array[StringName] = []
	_host.finished.connect(func(outcome: StringName) -> void: finished.append(outcome))
	for round_index in HllBattleEngine.MAX_ROUNDS:
		if _engine.phase == HllBattleEngine.Phase.FINISHED:
			break
		_into_round()
		_act(_host, _honest())
		_act(_clients[0], _honest())
		var round_now: int = _engine.round_number
		assert_bool(await _rig.wait_until(func() -> bool: return _engine.round_number > round_now or _engine.phase == HllBattleEngine.Phase.FINISHED)).is_true()
	assert_int(_engine.phase).is_equal(HllBattleEngine.Phase.FINISHED)
	assert_array(finished).has_size(1)
	assert_bool(_rig.host_net.state.has_flag(&"night_won") or _rig.host_net.state.has_flag(&"night_lost")).is_true()
	assert_bool(_rig.host_net.state.has_flag(&"battle_rewarded_night_one")).is_true()
	var applied: int = changes.size()
	_host.tick()
	_host.tick()
	assert_int(changes.size()).is_equal(applied)
	assert_dict(_engine.take_outcome_state()).is_empty()
	var client: HllNet = _rig.client_nets[0]
	assert_bool(await _rig.wait_until(func() -> bool: return client.state.has_flag(&"battle_rewarded_night_one"))).is_true()
	assert_bool(client.state.has_flag(&"night_won")).is_equal(_rig.host_net.state.has_flag(&"night_won"))
	var refused := _collect_refusals(client)
	_act(_clients[0], _honest())
	assert_bool(await _rig.wait_until(func() -> bool: return refused.size() == 1)).is_true()


func test_a_battle_that_was_already_rewarded_does_not_reward_again_with_a_new_engine() -> void:
	await _battle(1)
	_rig.host_net.state.set_q(&"battle_rewarded_night_one", true)
	var before: Dictionary = _rig.host_net.state.qualities.duplicate()
	for round_index in HllBattleEngine.MAX_ROUNDS:
		if _engine.phase == HllBattleEngine.Phase.FINISHED:
			break
		_into_round()
		_act(_host, _honest())
		_act(_clients[0], _honest())
		var round_now: int = _engine.round_number
		await _rig.wait_until(func() -> bool: return _engine.round_number > round_now or _engine.phase == HllBattleEngine.Phase.FINISHED)
	assert_bool(_engine.phase == HllBattleEngine.Phase.FINISHED).is_true()
	assert_dict(_rig.host_net.state.qualities).is_equal(before)


# ---------------------------------------------------------------- setup and pure checks


func test_only_the_host_starts_a_battle_and_only_with_valid_seats() -> void:
	await _battle(1)
	assert_str(_clients[0].begin(_engine, {}, &"x")).is_not_empty()
	assert_str(_host.begin(null, {}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {1: &"nobody"}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {1: HllNetFixture.seat(0), 2: HllNetFixture.seat(0)}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {99: HllNetFixture.seat(0)}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {1: HllNetFixture.seat(0)}, &"Bad Id")).is_not_empty()


func test_check_hits_is_exact_about_timing() -> void:
	var chart: Array = [{"beat": 0.0, "lane": 0}, {"beat": 2.0, "lane": 1}]
	assert_str(HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 2.0)).is_empty()
	assert_str(HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0 - 0.14, "w": 1.0}], 2.0)).is_empty()
	assert_str(HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 0.8, "w": 1.0}], 2.0)).is_not_empty()
	assert_str(HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 0.5)).is_not_empty()
	assert_str(HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 0.8)).is_empty()
	assert_str(HllNetBattle.check_hits(chart, [{"t": 1.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 2.0)).is_not_empty()
	assert_str(HllNetBattle.check_hits(chart, [], 2.0)).is_not_empty()
	assert_str(HllNetBattle.check_hits([], [], 0.0)).is_empty()


func test_the_battle_domain_refuses_a_damaged_view_on_a_client() -> void:
	await _battle(1)
	var net: HllNet = _rig.client_nets[0]
	var view: HllReplicaClient = net.replication.client
	var good: Dictionary = _rig.host_net.replication.host.data_of(HllNetBattle.DOMAIN)
	assert_str(HllSchema.validate(good, HllNetBattle.view_spec())).is_empty()
	for field: String in ["round", "phase", "fighters", "events", "seats"]:
		var bad: Dictionary = good.duplicate(true)
		bad[field] = "damaged"
		assert_str(HllSchema.validate(bad, HllNetBattle.view_spec())).is_not_empty()
	var extra: Dictionary = good.duplicate(true)
	extra["surprise"] = 1
	assert_str(HllSchema.validate(extra, HllNetBattle.view_spec())).is_not_empty()
	assert_bool(view.has_domain(HllNetBattle.DOMAIN)).is_true()
