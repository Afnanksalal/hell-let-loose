extends GdUnitTestSuite
## Items over the network: the host owns the ledger, clients ask, everyone sees the result.

var _rig: HllTestRig
var _host_ledger: HllItemLedger
var _host_items: HllNetItems
var _client_ledgers: Array[HllItemLedger] = []
var _client_items: Array[HllNetItems] = []
var _effects: Array[Dictionary] = []
var _n: int = 0


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func _ledger(with_lamp: bool = true) -> HllItemLedger:
	var ledger := HllItemLedger.new()
	var cookie := HllItemLedger.Kind.new()
	cookie.id = &"cookie"
	cookie.consumable = true
	cookie.use_effects = [{"quality": &"cookies_eaten", "op": "add", "value": 1}]
	ledger.define_kind(cookie)
	if with_lamp:
		var lamp := HllItemLedger.Kind.new()
		lamp.id = &"lamp"
		lamp.usable_phases = [Phase.Id.NIGHT]
		lamp.use_effects = [{"quality": &"has_light", "op": "set", "value": true}]
		ledger.define_kind(lamp)
	ledger.add_spot(&"nursery")
	ledger.add_spot(&"shelf")
	if with_lamp:
		ledger.add_item(&"lamp_one", &"lamp", &"nursery")
	ledger.add_item(&"cookie_one", &"cookie", &"nursery")
	ledger.add_item(&"cookie_two", &"cookie", &"shelf")
	return ledger


func _setup(clients: int, started: bool = true) -> void:
	_rig = auto_free(HllTestRig.new())
	add_child(_rig)
	_rig.build(clients)
	assert_bool(await _rig.connect_all()).is_true()
	_host_ledger = _ledger()
	_host_items = HllNetItems.new(_rig.host_net, _host_ledger, &"nursery")
	assert_str(_host_items.attach()).is_empty()
	_effects = []
	_host_items.effects_ready.connect(
		func(_pid: int, item: StringName, effects: Array[Dictionary]) -> void:
			_effects.append({"item": item, "effects": effects})
	)
	_client_ledgers = []
	_client_items = []
	for net: HllNet in _rig.client_nets:
		# A client's ledger starts with the same definitions; the host's copy replaces its items.
		var ledger := _ledger()
		var items := HllNetItems.new(net, ledger, &"nursery")
		assert_str(items.attach()).is_empty()
		_client_ledgers.append(ledger)
		_client_items.append(items)
	_host_items.sync_actors()
	if started:
		_rig.host_session.start()
		await _rig.wait_frames(3)


func _next_id() -> String:
	_n += 1
	return "req_%d" % _n


func _refusals(net: HllNet) -> Array[String]:
	var out: Array[String] = []
	net.action_rejected.connect(func(_k: StringName, reason: String) -> void: out.append(reason))
	return out


func test_a_client_picks_up_an_item_and_every_ledger_agrees() -> void:
	await _setup(2)
	var actor: StringName = HllNetItems.actor_for(_rig.client_nets[0].local_pid)
	assert_bool(_client_items[0].request(&"pick_up", &"cookie_one", _next_id())).is_true()
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _host_ledger.holder_of(&"cookie_one") == actor
			)
		)
		. is_true()
	)
	for ledger in _client_ledgers:
		(
			assert_bool(
				await _rig.wait_until(
					func() -> bool: return ledger.holder_of(&"cookie_one") == actor
				)
			)
			. is_true()
		)
		assert_array(ledger.check_invariants()).is_empty()


func test_two_players_racing_for_one_item_get_one_winner() -> void:
	await _setup(2)
	var first := _refusals(_rig.client_nets[0])
	var second := _refusals(_rig.client_nets[1])
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	_client_items[1].request(&"pick_up", &"cookie_one", _next_id())
	(
		assert_bool(await _rig.wait_until(func() -> bool: return first.size() + second.size() == 1))
		. is_true()
	)
	assert_array(_host_ledger.check_invariants()).is_empty()
	var holder: StringName = _host_ledger.holder_of(&"cookie_one")
	(
		assert_bool(
			(
				holder == HllNetItems.actor_for(_rig.client_nets[0].local_pid)
				or holder == HllNetItems.actor_for(_rig.client_nets[1].local_pid)
			)
		)
		. is_true()
	)
	assert_int(_host_ledger.held_by(holder).size()).is_equal(1)


func test_using_an_item_gives_its_effects_once_even_when_the_request_is_repeated() -> void:
	await _setup(1)
	var client: HllNet = _rig.client_nets[0]
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _host_ledger.holder_of(&"cookie_one") != &""
			)
		)
		. is_true()
	)
	_client_items[0].request(&"use", &"cookie_one", "eat_it")
	assert_bool(await _rig.wait_until(func() -> bool: return _effects.size() == 1)).is_true()
	assert_bool(_host_ledger.is_gone(&"cookie_one")).is_true()
	# The same ledger request id under a new network id is answered with the first result.
	_client_items[0].request(&"use", &"cookie_one", "eat_it")
	# The same network id again, as after a reconnect, is not run at all.
	client.rpc_id(
		1, "_srv_request", "item_act", {"id": "eat_it", "verb": "use", "item": "cookie_one"}, 1
	)
	await _rig.wait_frames(15)
	assert_int(_effects.size()).is_equal(1)
	assert_int(_effects[0]["effects"].size()).is_equal(1)


func test_a_use_that_the_ledger_refuses_gives_no_effects() -> void:
	await _setup(1)
	var reasons := _refusals(_rig.client_nets[0])
	_client_items[0].request(&"use", &"cookie_one", _next_id())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_bool(_effects.is_empty()).is_true()
	assert_bool(_host_ledger.is_gone(&"cookie_one")).is_false()


func test_an_item_that_works_only_at_night_is_refused_by_day() -> void:
	await _setup(1)
	var reasons := _refusals(_rig.client_nets[0])
	_client_items[0].request(&"pick_up", &"lamp_one", _next_id())
	(
		assert_bool(
			await _rig.wait_until(func() -> bool: return _host_ledger.holder_of(&"lamp_one") != &"")
		)
		. is_true()
	)
	_client_items[0].request(&"use", &"lamp_one", _next_id())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_bool(_effects.is_empty()).is_true()
	_rig.host_session.advance()
	_rig.host_session.advance()
	_client_items[0].request(&"use", &"lamp_one", _next_id())
	assert_bool(await _rig.wait_until(func() -> bool: return _effects.size() == 1)).is_true()


func test_the_host_measures_the_distance_not_the_client() -> void:
	await _setup(1)
	_host_items.distance_of = func(_pid: int, _item: StringName) -> float: return 500.0
	var reasons := _refusals(_rig.client_nets[0])
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 1)).is_true()
	assert_str(reasons[0]).is_equal("too far away")
	_host_items.distance_of = func(_pid: int, _item: StringName) -> float: return 5.0
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _host_ledger.holder_of(&"cookie_one") != &""
			)
		)
		. is_true()
	)


func test_malformed_item_requests_are_refused_without_touching_the_ledger() -> void:
	await _setup(1)
	var client: HllNet = _rig.client_nets[0]
	var reasons := _refusals(client)
	var before: String = var_to_str(_host_ledger.to_dict())
	var bad: Array[Dictionary] = [
		{},
		{"id": "x", "verb": "pick_up"},
		{"id": "", "verb": "pick_up", "item": "cookie_one"},
		{"id": "x", "verb": "pick_up", "item": "Cookie One"},
		{"id": "x", "verb": "pick_up", "item": "cookie_one", "actor": "p1"},
		{"id": "x", "verb": "teleport", "item": "cookie_one"},
		{"id": "x", "verb": "pick_up", "item": "no_such_item"},
		{"id": "x".repeat(200), "verb": "pick_up", "item": "cookie_one"},
		{"id": 5, "verb": "pick_up", "item": "cookie_one"},
	]
	for payload in bad:
		client.request_action(HllNetItems.KIND, payload)
	(
		assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == bad.size()))
		. is_true()
	)
	assert_str(var_to_str(_host_ledger.to_dict())).is_equal(before)


func test_a_player_cannot_act_for_another_players_hands() -> void:
	await _setup(2)
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _host_ledger.holder_of(&"cookie_one") != &""
			)
		)
		. is_true()
	)
	var reasons := _refusals(_rig.client_nets[1])
	_client_items[1].request(&"put_down", &"cookie_one", _next_id(), &"shelf")
	_client_items[1].request(&"use", &"cookie_one", _next_id())
	assert_bool(await _rig.wait_until(func() -> bool: return reasons.size() == 2)).is_true()
	(
		assert_bool(
			(
				_host_ledger.holder_of(&"cookie_one")
				== HllNetItems.actor_for(_rig.client_nets[0].local_pid)
			)
		)
		. is_true()
	)


func test_items_a_player_holds_stay_through_a_reconnect_and_return_when_the_slot_is_lost() -> void:
	await _setup(1)
	var client: HllNet = _rig.client_nets[0]
	var actor: StringName = HllNetItems.actor_for(client.local_pid)
	_client_items[0].request(&"pick_up", &"cookie_one", _next_id())
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _host_ledger.holder_of(&"cookie_one") == actor
			)
		)
		. is_true()
	)
	var old_peer: int = client.local_id()
	client.leave(false)
	(
		assert_bool(
			await _rig.wait_until(func() -> bool: return not _rig.host_net.peers.has(old_peer))
		)
		. is_true()
	)
	assert_bool(_host_ledger.holder_of(&"cookie_one") == actor).is_true()
	client.reconnect()
	(
		assert_bool(await _rig.wait_until(func() -> bool: return _rig.host_net.peers.size() == 2))
		. is_true()
	)
	assert_bool(_host_ledger.holder_of(&"cookie_one") == actor).is_true()
	(
		assert_bool(
			await _rig.wait_until(
				func() -> bool: return _client_ledgers[0].holder_of(&"cookie_one") == actor
			)
		)
		. is_true()
	)
	# Now the player drops and never comes back.
	var clock := HllFakeClock.new()
	_rig.host_net.now_msec = func() -> int: return clock.now_msec
	client.leave(false)
	(
		assert_bool(await _rig.wait_until(func() -> bool: return _rig.host_net.peers.size() == 1))
		. is_true()
	)
	clock.advance(HllNet.RECONNECT_GRACE_MSEC)
	_rig.host_net._host_tick()
	assert_bool(_host_ledger.holder_of(&"cookie_one") == &"").is_true()
	assert_bool(_host_ledger.spot_of(&"cookie_one") == &"nursery").is_true()
	assert_array(_host_ledger.check_invariants()).is_empty()


func test_a_client_whose_ledger_cannot_hold_the_host_items_reports_it() -> void:
	await _setup(1)
	var odd := HllItemLedger.new()
	odd.add_spot(&"nursery")
	var items := HllNetItems.new(_rig.client_nets[0], odd, &"nursery")
	var problems: Array[String] = []
	items.mirror_failed.connect(func(reason: String) -> void: problems.append(reason))
	items._on_replica_changed(HllNetItems.DOMAIN)
	assert_array(problems).has_size(1)
	assert_array(odd.item_ids()).is_empty()


func test_the_replicated_items_must_fit_the_item_schema() -> void:
	var spec: Dictionary = HllNetItems.items_spec()
	(
		assert_str(
			HllSchema.validate({"a_cookie": {"kind": "cookie", "place": "world:nursery"}}, spec)
		)
		. is_empty()
	)
	for bad: Variant in [
		5,
		{"a": {"kind": "cookie"}},
		{"a": {"kind": "Cookie", "place": "gone"}},
		{"a": {"kind": "cookie", "place": "gone", "x": 1}}
	]:
		assert_str(HllSchema.validate(bad, spec)).is_not_empty()
