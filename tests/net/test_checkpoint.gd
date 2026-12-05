extends GdUnitTestSuite
## Host loss, checkpoints and resuming a game, plus the session's phase replication.

const PATH: String = "user://test_checkpoint_net.json"


func after_test() -> void:
	HllCheckpoint.delete(PATH)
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


func _ledger() -> HllItemLedger:
	var ledger := HllItemLedger.new()
	var cookie := HllItemLedger.Kind.new()
	cookie.id = &"cookie"
	ledger.define_kind(cookie)
	ledger.add_spot(&"nursery")
	ledger.add_item(&"cookie_one", &"cookie", &"nursery")
	return ledger


## A host with progress: flags, a journal entry, a day, a phase and an item in a hand.
func _played_rig() -> HllTestRig:
	var rig := _rig(1)
	var campaign := CampaignState.new()
	campaign.set_q(&"cookies", 4)
	campaign.set_q(&"door_open", true)
	campaign.log_event(&"story", &"found_cookie", {"n": 1})
	rig.host_net.set_campaign(campaign)
	var ledger := _ledger()
	var items := HllNetItems.new(rig.host_net, ledger, &"nursery")
	items.attach()
	var client_items := HllNetItems.new(rig.client_nets[0], _ledger(), &"nursery")
	client_items.attach()
	assert_bool(await rig.connect_all()).is_true()
	rig.host_session.start()
	rig.host_session.advance()
	rig.host_session.advance()
	campaign.day_index = 0
	ledger.add_actor(HllNetItems.actor_for(rig.client_nets[0].local_pid))
	ledger.pick_up(HllNetItems.actor_for(rig.client_nets[0].local_pid), &"cookie_one", 0.0, &"r1")
	rig.host_net.replication.flush()
	var mirror := rig.client_nets[0]
	var synced := func() -> bool:
		var held: Dictionary = mirror.replication.data(HllNetItems.DOMAIN)
		return (
			mirror.state.get_q(&"cookies") == 4
			and mirror.replication.data(HllSession.PHASE_DOMAIN).get("phase", -1) == Phase.Id.NIGHT
			and String((held.get("cookie_one", {}) as Dictionary).get("place", "")).begins_with(
				"held:"
			)
			and mirror.state.journal.size() == 1
		)
	assert_bool(await rig.wait_until(synced)).is_true()
	return rig


func test_a_checkpoint_holds_the_agreed_progress_and_passes_its_schema() -> void:
	var rig: HllTestRig = await _played_rig()
	var data := HllCheckpoint.capture(rig.host_net)
	assert_str(HllSchema.validate(HllSaveCodec.revive(data), HllCheckpoint.schema())).is_empty()
	assert_int(data["phase"]["phase"]).is_equal(Phase.Id.NIGHT)
	assert_bool(data["phase"]["running"]).is_true()
	assert_int(data["campaign"]["qualities"]["cookies"]).is_equal(4)
	assert_int(data["campaign"]["journal"].size()).is_equal(1)
	assert_bool(data["items"]["items"].has("cookie_one")).is_true()
	assert_array(data["players"]).contains_exactly_in_any_order(["Hosty", "Client0"])


func test_a_checkpoint_survives_a_file_round_trip_and_a_damaged_file_is_reported() -> void:
	var rig: HllTestRig = await _played_rig()
	var data := HllCheckpoint.capture(rig.host_net)
	assert_int(HllCheckpoint.save(data, PATH)).is_equal(OK)
	var loaded := HllCheckpoint.load_result(PATH)
	assert_bool(loaded.ok()).is_true()
	assert_int(loaded.payload["campaign"]["qualities"]["cookies"]).is_equal(4)
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{ this is not a checkpoint")
	file.close()
	DirAccess.remove_absolute(PATH + HllSaveStore.BACKUP_SUFFIX)
	var damaged := HllCheckpoint.load_result(PATH)
	assert_bool(damaged.ok()).is_false()
	assert_str(damaged.message).is_not_empty()
	assert_bool(HllCheckpoint.load_result("user://missing_checkpoint_net.json").ok()).is_false()


func test_a_client_writes_a_checkpoint_the_moment_the_host_is_lost() -> void:
	var rig: HllTestRig = await _played_rig()
	var client: HllNet = rig.client_nets[0]
	client.checkpoint_path = PATH
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return client.state.get_q(&"cookies") == 4)
		)
		. is_true()
	)
	var cond_1 := func() -> bool:
		return client.replication.data(HllSession.PHASE_DOMAIN).get("phase", -1) == Phase.Id.NIGHT
	assert_bool(await rig.wait_until(cond_1)).is_true()
	var lost: Array[bool] = []
	client.host_lost.connect(func() -> void: lost.append(true))
	rig.host_net.leave()
	assert_bool(await rig.wait_until(func() -> bool: return lost.size() == 1, 8.0)).is_true()
	var loaded := HllCheckpoint.load_result(PATH)
	assert_bool(loaded.ok()).is_true()
	assert_int(loaded.payload["campaign"]["qualities"]["cookies"]).is_equal(4)
	assert_int(loaded.payload["phase"]["phase"]).is_equal(Phase.Id.NIGHT)
	assert_bool(loaded.payload["items"]["items"].has("cookie_one")).is_true()


func test_a_new_host_resumes_from_a_checkpoint_with_the_flags_phase_and_items() -> void:
	var old: HllTestRig = await _played_rig()
	var data := HllCheckpoint.capture(old.client_nets[0])
	old.host_net.leave()
	old.client_nets[0].leave()
	var rig := _rig(1)
	var ledger := _ledger()
	var items := HllNetItems.new(rig.host_net, ledger, &"nursery")
	items.attach()
	assert_int(rig.start_host()).is_equal(OK)
	(
		assert_str(
			HllCheckpoint.apply_to_host(data, rig.host_net, rig.host_session, ledger, &"nursery")
		)
		. is_empty()
	)
	assert_int(rig.host_net.state.get_q(&"cookies")).is_equal(4)
	assert_bool(rig.host_net.state.has_flag(&"door_open")).is_true()
	assert_int(rig.host_net.state.journal.size()).is_equal(1)
	assert_int(rig.host_session.phase).is_equal(Phase.Id.NIGHT)
	assert_bool(rig.host_session.running).is_true()
	# Whoever held the cookie is not here, so it is back on the floor of the nursery.
	assert_bool(ledger.holder_of(&"cookie_one") == &"").is_true()
	assert_bool(ledger.spot_of(&"cookie_one") == &"nursery").is_true()
	rig.host_net.allow_late_join = true
	assert_int(rig.join_client(0)).is_equal(OK)
	var joined: HllNet = rig.client_nets[0]
	(
		assert_bool(
			await rig.wait_until(func() -> bool: return joined.state.get_q(&"cookies") == 4)
		)
		. is_true()
	)
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.client_sessions[0].phase == Phase.Id.NIGHT
			)
		)
		. is_true()
	)


func test_a_checkpoint_that_does_not_fit_is_refused_and_changes_nothing() -> void:
	var old: HllTestRig = await _played_rig()
	var good := HllCheckpoint.capture(old.host_net)
	old.host_net.leave()
	old.client_nets[0].leave()
	var rig := _rig(0)
	assert_int(rig.start_host()).is_equal(OK)
	rig.host_net.state.set_q(&"mine", 1)
	var bad_phase: Dictionary = good.duplicate(true)
	bad_phase["phase"]["phase"] = 17
	var bad_day: Dictionary = good.duplicate(true)
	bad_day["campaign"]["day_index"] = -3
	var bad_items: Dictionary = good.duplicate(true)
	bad_items["items"]["items"]["cookie_one"]["kind"] = "no_such_kind"
	var extra: Dictionary = good.duplicate(true)
	extra["surprise"] = true
	var ledger := _ledger()
	var before: String = var_to_str(ledger.to_dict())
	for bad: Dictionary in [bad_phase, bad_day, bad_items, extra, {}]:
		(
			assert_str(
				HllCheckpoint.apply_to_host(bad, rig.host_net, rig.host_session, ledger, &"nursery")
			)
			. is_not_empty()
		)
	assert_int(rig.host_net.state.get_q(&"mine")).is_equal(1)
	assert_bool(rig.host_session.running).is_false()
	assert_str(var_to_str(ledger.to_dict())).is_equal(before)


func test_only_a_host_can_resume() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var data := HllCheckpoint.capture(rig.host_net)
	(
		assert_str(HllCheckpoint.apply_to_host(data, rig.client_nets[0], rig.client_sessions[0]))
		. is_not_empty()
	)
	assert_str(rig.client_sessions[0].resume_from(data["phase"])).is_not_empty()


func test_replaying_a_checkpoint_does_not_repeat_a_reward() -> void:
	var rig := _rig(0)
	assert_int(rig.start_host()).is_equal(OK)
	var data := {
		"campaign": CampaignState.new().to_dict(),
		"phase": {"phase": 0, "day": 2, "running": true, "interrupted": false},
		"items": {"items": {}},
		"players": ["A"],
	}
	data["campaign"]["qualities"] = {"battle_rewarded_night_one": true, "night_won": true}
	assert_str(HllCheckpoint.apply_to_host(data, rig.host_net, rig.host_session)).is_empty()
	assert_bool(rig.host_net.state.has_flag(&"battle_rewarded_night_one")).is_true()
	assert_int(rig.host_session.machine.day).is_equal(2)
	assert_str(HllCheckpoint.apply_to_host(data, rig.host_net, rig.host_session)).is_empty()
	assert_int(rig.host_net.state.qualities.size()).is_equal(2)


# ---------------------------------------------------------------- session phase replication


func test_the_phase_is_replicated_and_a_client_that_missed_it_catches_up() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	var session: HllSession = rig.client_sessions[0]
	rig.host_session.start()
	rig.host_session.advance()
	(
		assert_bool(await rig.wait_until(func() -> bool: return session.phase == Phase.Id.SUNSET))
		. is_true()
	)
	var cond_2 := func() -> bool:
		return (
			rig.client_nets[0].replication.data(HllSession.PHASE_DOMAIN).get("phase", -1)
			== Phase.Id.SUNSET
		)
	assert_bool(await rig.wait_until(cond_2)).is_true()
	# The client lost its phase (as if the push had been dropped): the replica restores it.
	session.machine.sync(Phase.Id.DAY, 0)
	assert_int(session.phase).is_equal(Phase.Id.DAY)
	session._on_replica_changed(HllSession.PHASE_DOMAIN)
	assert_int(session.phase).is_equal(Phase.Id.SUNSET)


func test_a_phase_domain_with_wrong_values_is_refused() -> void:
	var spec: Dictionary = HllSession.phase_domain_spec()
	var good := {"phase": 2, "day": 3, "running": true, "interrupted": false}
	assert_str(HllSchema.validate(good, spec)).is_empty()
	for field: String in ["phase", "day", "running", "interrupted"]:
		var bad: Dictionary = good.duplicate()
		bad[field] = "x"
		assert_str(HllSchema.validate(bad, spec)).is_not_empty()
	var out_of_range: Dictionary = good.duplicate()
	out_of_range["phase"] = 5
	assert_str(HllSchema.validate(out_of_range, spec)).is_not_empty()


func test_a_flood_of_battle_actions_is_rate_limited() -> void:
	var rig := _rig(1)
	assert_bool(await rig.connect_all()).is_true()
	rig.host_net.rate = HllRateLimiter.new(3.0, 0.0)
	var client: HllNet = rig.client_nets[0]
	var battle := HllNetBattle.new(client, func() -> int: return 0)
	assert_str(battle.attach()).is_empty()
	for i in 20:
		battle.request_act(1, &"diaper_bomb", &"sock_monster", [])
	(
		assert_bool(
			await rig.wait_until(
				func() -> bool: return rig.host_net.rate.refused(client.local_id()) > 0
			)
		)
		. is_true()
	)
	assert_int(rig.host_net.rate.refused(client.local_id())).is_greater_equal(10)


# ---------------------------------------------------------------- memory and habit tables


func _tables() -> Dictionary:
	var state := CampaignState.new()
	var memory := HllMemory.new()
	memory.learn(&"binky_blast", state, 0.7)
	var habits := HllMemory.new(HllLoopRules.habit_config())
	habits.learn(HllLoopRules.HABIT_DOG, state, 0.4)
	return {
		"memory": HllSaveCodec.plain_data(memory.to_dict()),
		"habits": HllSaveCodec.plain_data(habits.to_dict()),
	}


## A played game whose host replicates its memory tables.
func _rig_with_memories() -> HllTestRig:
	var tables := _tables()
	var rig := _rig(1)
	(
		assert_str(HllCheckpoint.declare_memory(rig.host_net, func() -> Dictionary: return tables))
		. is_empty()
	)
	assert_str(HllCheckpoint.declare_memory(rig.client_nets[0])).is_empty()
	assert_bool(await rig.connect_all()).is_true()
	rig.host_session.start()
	rig.host_net.replication.flush()
	var mirror := rig.client_nets[0]
	var synced := func() -> bool:
		return not mirror.replication.data(HllCheckpoint.MEMORY_DOMAIN).is_empty()
	assert_bool(await rig.wait_until(synced)).is_true()
	return rig


func test_a_clients_checkpoint_carries_the_hosts_memory_and_habits() -> void:
	var rig: HllTestRig = await _rig_with_memories()
	var data := HllCheckpoint.capture(rig.client_nets[0])
	assert_str(HllSchema.validate(HllSaveCodec.revive(data), HllCheckpoint.schema())).is_empty()
	assert_int(HllCheckpoint.save(data, PATH)).is_equal(OK)
	var loaded := HllCheckpoint.load_result(PATH)
	assert_bool(loaded.ok()).is_true()
	var memories := HllCheckpoint.memories_of(loaded.payload)
	assert_float((memories["memory"] as HllMemory).strength_of(&"binky_blast")).is_equal_approx(
		0.7, 0.0001
	)
	(
		assert_float((memories["habits"] as HllMemory).strength_of(HllLoopRules.HABIT_DOG))
		. is_equal_approx(0.4, 0.0001)
	)


func test_a_checkpoint_from_before_the_tables_loads_with_empty_ones() -> void:
	var rig: HllTestRig = await _played_rig()
	var data := HllCheckpoint.capture(rig.host_net)
	data.erase("memory")
	assert_str(HllSchema.validate(HllSaveCodec.revive(data), HllCheckpoint.schema())).is_empty()
	assert_int(HllCheckpoint.save(data, PATH)).is_equal(OK)
	var memories := HllCheckpoint.memories_of(HllCheckpoint.load_result(PATH).payload)
	assert_dict((memories["memory"] as HllMemory).entries).is_empty()
	assert_dict((memories["habits"] as HllMemory).entries).is_empty()


func test_damaged_memory_tables_make_the_checkpoint_unusable() -> void:
	var rig: HllTestRig = await _played_rig()
	var data := HllCheckpoint.capture(rig.host_net)
	for bad: Variant in [
		{"memory": {}}, {"memory": "x", "habits": "y"}, {"memory": {}, "habits": {}, "more": 1}
	]:
		data["memory"] = bad
		(
			assert_str(HllSchema.validate(HllSaveCodec.revive(data), HllCheckpoint.schema()))
			. is_not_empty()
		)
	var ledger := _ledger()
	var before := rig.host_net.state.to_dict()
	(
		assert_str(
			HllCheckpoint.apply_to_host(data, rig.host_net, rig.host_session, ledger, &"nursery")
		)
		. is_not_empty()
	)
	assert_dict(rig.host_net.state.to_dict()).is_equal(before)


func test_a_client_refuses_a_memory_domain_of_the_wrong_shape() -> void:
	(
		assert_str(HllCheckpoint._check_memory({"memory": {}, "habits": {}, "extra": true}))
		. is_not_empty()
	)
	assert_str(HllCheckpoint._check_memory(_tables())).is_empty()
	assert_str(HllCheckpoint._check_memory(HllCheckpoint.empty_tables())).is_empty()
