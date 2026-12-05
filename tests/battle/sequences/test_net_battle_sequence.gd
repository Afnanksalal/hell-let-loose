extends GdUnitTestSuite
## A move played as a fight sequence over real sockets: the host plans the kind, replays
## the client's log and takes the score of the replay.

var _clock: HllFakeClock
var _rig: HllTestRig
var _engine: HllBattleEngine
var _host: HllNetBattle
var _client: HllNetBattle
var _seed: int = 0
var _plan: Dictionary = {}


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


## A host and one seated client. `want_rhythm` picks a battle seed whose plan for the
## client's first move is the rhythm chart, otherwise one that is another kind.
func _battle(want_rhythm: bool = false) -> void:
	_clock = HllFakeClock.new()
	_rig = auto_free(HllTestRig.new())
	add_child(_rig)
	_rig.build(1)
	assert_bool(await _rig.connect_all()).is_true()
	var now := func() -> int: return _clock.now_msec
	_host = HllNetBattle.new(_rig.host_net, now)
	assert_str(_host.attach()).is_empty()
	_client = HllNetBattle.new(_rig.client_nets[0], now)
	assert_str(_client.attach()).is_empty()
	HllNetFixture.to_night(_rig)
	await _rig.wait_frames(3)
	_engine = HllBattleFixture.engine(5, 2)
	_engine.round_deadline_msec = _engine.round_started_msec + 600000
	var move_kind := int(HllBattleData.move(HllNetFixture.MOVE).kind)
	_seed = 1
	while true:
		_plan = HllSequenceDirector.plan_for_seat(_seed, 1, HllNetFixture.seat(1), move_kind)
		if (StringName(_plan["kind"]) == &"rhythm") == want_rhythm:
			break
		_seed += 1
	_host.sequence_seed = _seed
	_client.sequence_seed = _seed
	_host.sequence_history = HllSequenceHistory.new()
	var seats: Dictionary = {
		1: HllNetFixture.seat(0), _rig.client_nets[0].local_pid: HllNetFixture.seat(1)
	}
	assert_str(_host.begin(_engine, seats, &"night_seq")).is_empty()
	_clock.now_msec = _engine.round_started_msec + 60000


func _log(plan: Dictionary = _plan) -> Array[Dictionary]:
	var sequence := HllSequenceDirector.build(
		plan, HllSequenceDirector.party_for(HllNetFixture.seat(1))
	)
	var events := HllSequenceBot.perfect_log(sequence)
	HllSequenceBot.play(sequence, events)
	return sequence.finish()["events"]


func _send(kind: StringName, events: Array) -> bool:
	return _client.request_sequence(
		_engine.round_number, HllNetFixture.MOVE, HllNetFixture.ENEMY, kind, events
	)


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


func test_an_honest_log_is_replayed_and_scored_by_the_host() -> void:
	await _battle()
	var events := _log()
	assert_bool(_send(StringName(_plan["kind"]), events)).is_true()
	await _rig.wait_frames(5)
	var replay := HllSequenceReplay.verify(
		StringName(_plan["kind"]),
		int(_plan["seed"]),
		float(_plan["difficulty"]),
		HllSequenceDirector.party_for(HllNetFixture.seat(1)),
		events
	)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_true()
	assert_int(_accepted_amount(HllNetFixture.seat(1))).is_equal(
		roundi(float(replay["score"]) * 100.0)
	)


func test_the_host_remembers_what_it_dealt() -> void:
	await _battle()
	_send(StringName(_plan["kind"]), _log())
	await _rig.wait_frames(5)
	assert_int(_host.sequence_history.seen.size()).is_equal(1)
	assert_bool(_host.sequence_history.has_seen(HllSequenceDirector.key_of(_plan))).is_true()
	assert_array(_host.sequence_history.recent_kinds()).contains_exactly(
		[StringName(_plan["kind"])]
	)


func test_the_view_carries_the_seed_so_clients_plan_the_same_sequence() -> void:
	await _battle()
	var view := _host.view()
	assert_int(int(view["seq_seed"])).is_equal(_seed)
	assert_str(HllSchema.validate(view, HllNetBattle.view_spec())).is_empty()
	assert_dict(_client.sequence_plan_for(HllNetFixture.seat(1), HllNetFixture.MOVE, 1)).is_equal(
		_plan
	)
	assert_dict(_host.sequence_plan_for(HllNetFixture.seat(1), &"no_such_move", 1)).is_empty()


func test_a_client_cannot_pick_an_easier_kind() -> void:
	await _battle()
	var reasons := _refusals(_rig.client_nets[0])
	var other: StringName = &"needle" if StringName(_plan["kind"]) != &"needle" else &"chord"
	_send(other, _log())
	await _rig.wait_frames(5)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()
	assert_array(reasons).contains(["wrong sequence kind for this move"])
	# The honest request still works afterwards.
	assert_bool(_send(StringName(_plan["kind"]), _log())).is_true()
	await _rig.wait_frames(5)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_true()


func test_a_rhythm_move_has_to_use_the_chart_request() -> void:
	await _battle(true)
	var reasons := _refusals(_rig.client_nets[0])
	_send(&"rhythm", [])
	await _rig.wait_frames(5)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()
	assert_array(reasons).contains(["this move is played as a rhythm chart"])


func test_a_log_the_sequence_would_refuse_is_a_cheat() -> void:
	await _battle()
	var reasons := _refusals(_rig.client_nets[0])
	var events := _log()
	var late := events.duplicate(true)
	late.append({"t": 9999.0, "a": events[0]["a"], "v": 0.0, "p": 0})
	_send(StringName(_plan["kind"]), late)
	var wrong_slot := events.duplicate(true)
	wrong_slot[0]["p"] = 3
	_send(StringName(_plan["kind"]), wrong_slot)
	await _rig.wait_frames(6)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()
	assert_int(reasons.size()).is_greater_equal(1)


func test_a_log_from_the_future_is_refused() -> void:
	await _battle()
	_clock.now_msec = _engine.round_started_msec + 100
	var reasons := _refusals(_rig.client_nets[0])
	_send(StringName(_plan["kind"]), _log())
	await _rig.wait_frames(5)
	assert_bool(_engine.has_submitted(HllNetFixture.seat(1))).is_false()
	assert_array(reasons).contains(["an event is later than the round has run"])


func test_a_second_request_in_the_same_round_does_not_count_twice() -> void:
	await _battle()
	var reasons := _refusals(_rig.client_nets[0])
	_send(StringName(_plan["kind"]), _log())
	await _rig.wait_frames(4)
	_send(StringName(_plan["kind"]), _log())
	await _rig.wait_frames(4)
	var accepted := 0
	for event in _engine.event_log:
		if event["type"] == &"action_accepted" and event["actor"] == HllNetFixture.seat(1):
			accepted += 1
	assert_int(accepted).is_equal(1)
	assert_int(reasons.size()).is_greater_equal(1)
	assert_int(_host.sequence_history.seen.size()).is_equal(1)


func test_the_wire_form_is_validated_by_the_schema_before_the_host_sees_it() -> void:
	await _battle()
	var spec := HllNetBattle.sequence_spec()
	var good := {
		"round": 1,
		"move": "diaper_bomb",
		"target": "sock_monster",
		"kind": "mash",
		"events": [[0.5, 0, 1.0, 0]]
	}
	assert_str(HllSchema.validate(good, spec)).is_empty()
	for field: String in ["round", "move", "target", "kind", "events"]:
		var broken := good.duplicate(true)
		broken.erase(field)
		assert_str(HllSchema.validate(broken, spec)).is_not_empty()
	var bad_events: Array = [[[0.5, 0, 1.0]], [["x", 0, 1.0, 0]], ["nope"], [[0.5, 0, 1.0, 0, 9]]]
	for events: Array in bad_events:
		var broken := good.duplicate(true)
		broken["events"] = events
		assert_str(HllSchema.validate(broken, spec)).is_not_empty()
	var flood: Array = []
	for i in HllFightSequence.MAX_EVENTS + 1:
		flood.append([float(i), 0, 1.0, 0])
	var too_many := good.duplicate(true)
	too_many["events"] = flood
	assert_str(HllSchema.validate(too_many, spec)).is_not_empty()
	var extra := good.duplicate(true)
	extra["score"] = 5.0
	assert_str(HllSchema.validate(extra, spec)).is_not_empty()
	assert_bool(_client.request_sequence(1, &"a", &"b", &"no_such_kind", [])).is_false()
