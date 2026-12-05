# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## Setup validation, legal actions, request rejection, round timing, idle
## handling and party scaling.

const F := preload("res://tests/battle/battle_fixture.gd")


func _setup_error(
	party: Array[HllBattleParticipant], enemy_id: StringName = &"sock_monster"
) -> StringName:
	return HllBattleEngine.new().setup(
		1,
		party,
		HllBattleData.enemy(enemy_id),
		HllBattleData.all_moves(),
		HllBattleData.statuses(),
		HllBattleData.combos()
	)


# --- Setup -------------------------------------------------------------------


func test_setup_rejects_bad_party_sizes() -> void:
	assert_str(String(_setup_error(F.party(0)))).is_equal("party_size")
	assert_str(String(_setup_error(F.party(7)))).is_equal("party_size")
	assert_object(HllBattleEngine.create_default(1, F.party(0), &"sock_monster")).is_null()
	for size in range(1, 7):
		assert_str(String(_setup_error(F.party(size)))).is_equal("")


func test_setup_rejects_bad_seats() -> void:
	var dup := F.party(2)
	dup[1].id = dup[0].id
	assert_str(String(_setup_error(dup))).is_equal("duplicate_seat")
	var empty_id := F.party(1)
	empty_id[0].id = &""
	assert_str(String(_setup_error(empty_id))).is_equal("bad_seat")
	var clash := F.party(1)
	clash[0].id = &"sock_monster"
	assert_str(String(_setup_error(clash))).is_equal("bad_seat")
	var no_hp := F.party(1, 0)
	assert_str(String(_setup_error(no_hp))).is_equal("bad_seat")
	var huge := F.party(1, 1000)
	assert_str(String(_setup_error(huge))).is_equal("bad_seat")
	var no_moves := F.party(1)
	no_moves[0].move_ids = []
	assert_str(String(_setup_error(no_moves))).is_equal("bad_seat")
	var ghost := F.party(1)
	ghost[0].move_ids = [&"not_a_move"]
	assert_str(String(_setup_error(ghost))).is_equal("unknown_move")


func test_setup_rejects_bad_enemy_and_missing_statuses() -> void:
	var engine := HllBattleEngine.new()
	var moves := HllBattleData.all_moves()
	var statuses := HllBattleData.statuses()
	var combos := HllBattleData.combos()
	assert_str(String(engine.setup(1, F.party(1), null, moves, statuses, combos))).is_equal(
		"bad_enemy"
	)
	var surge_one := HllBattleData.enemy(&"sock_monster").duplicate() as HllEnemy
	surge_one.surge_every = 1
	assert_str(String(engine.setup(1, F.party(1), surge_one, moves, statuses, combos))).is_equal(
		"bad_enemy"
	)
	var no_name := HllBattleData.enemy(&"sock_monster").duplicate() as HllEnemy
	no_name.surge_name = ""
	assert_str(String(engine.setup(1, F.party(1), no_name, moves, statuses, combos))).is_equal(
		"bad_enemy"
	)
	var bad_guard := HllBattleData.enemy(&"sock_monster").duplicate() as HllEnemy
	bad_guard.guard_mult = 0.0
	assert_str(String(engine.setup(1, F.party(1), bad_guard, moves, statuses, combos))).is_equal(
		"bad_enemy"
	)
	var fewer := statuses.duplicate()
	fewer.erase(&"sticky")
	(
		assert_str(
			String(
				engine.setup(
					1, F.party(1), HllBattleData.enemy(&"sock_monster"), moves, fewer, combos
				)
			)
		)
		. is_equal("unknown_status")
	)
	assert_int(engine.phase).is_equal(HllBattleEngine.Phase.FINISHED)


func test_fresh_engine_state() -> void:
	var engine := F.engine(1, 2)
	assert_int(engine.phase).is_equal(HllBattleEngine.Phase.PLANNING)
	assert_int(engine.round_number).is_equal(1)
	assert_int(engine.round_deadline_msec).is_equal(HllBattleEngine.DEFAULT_ROUND_MSEC)
	assert_int(engine.fighter(&"sock_monster").hp).is_equal(217)
	assert_object(engine.intent).is_not_null()
	assert_array(engine.check_invariants()).is_empty()
	assert_bool(engine.is_guarded()).is_true()


func test_data_loaders_cover_combos_and_enemy_behavior() -> void:
	assert_int(HllBattleData.combos().size()).is_equal(3)
	for combo in HllBattleData.combos():
		assert_bool(HllBattleData.baby_move_ids().has(combo.move_a)).is_true()
		assert_bool(HllBattleData.baby_move_ids().has(combo.move_b)).is_true()
	var sock := HllBattleData.enemy(&"sock_monster")
	assert_float(sock.guard_mult).is_equal_approx(0.35, 0.0001)
	assert_int(sock.surge_every).is_equal(3)
	var mobile := HllBattleData.enemy(&"haunted_mobile")
	assert_int(mobile.surge_every).is_equal(0)
	assert_float(mobile.guard_mult).is_equal_approx(1.0, 0.0001)
	assert_int(HllBattleData.all_moves().size()).is_greater_equal(14)


# --- Legal actions -----------------------------------------------------------


func test_legal_moves_and_targets() -> void:
	var engine := F.engine(1, 2)
	assert_int(engine.legal_moves(&"baby_0").size()).is_equal(8)
	assert_array(engine.legal_targets(&"baby_0", &"binky_blast")).is_equal([&"sock_monster"])
	assert_array(engine.legal_targets(&"baby_0", &"nap_shield")).is_equal([&"baby_0"])
	assert_array(engine.legal_targets(&"baby_0", &"cuddle_heal")).is_equal([&"baby_0", &"baby_1"])
	assert_array(engine.legal_targets(&"baby_0", &"sock_slam")).is_empty()
	assert_array(engine.legal_moves(&"sock_monster")).is_empty()
	assert_array(engine.legal_moves(&"ghost")).is_empty()


func test_downed_allies_are_only_legal_for_heals() -> void:
	var buff := F.make_move(&"m_buff", HllMove.Kind.BUFF, 0, HllMove.Target.ALLY)
	var heal := F.make_move(&"m_heal", HllMove.Kind.HEAL, 10, HllMove.Target.ALLY)
	var engine := F.custom([buff, heal], {})
	var down := engine.fighter(&"baby_1")
	down.hp = 0
	down.downed = true
	assert_array(engine.legal_targets(&"baby_0", &"m_buff")).is_equal([&"baby_0"])
	assert_array(engine.legal_targets(&"baby_0", &"m_heal")).is_equal([&"baby_0", &"baby_1"])
	assert_array(engine.legal_moves(&"baby_1")).is_empty()


# --- Rejection ---------------------------------------------------------------


func test_accepts_a_valid_action_and_logs_it() -> void:
	var engine := F.engine(1, 2)
	var receipt := F.act(engine, &"baby_0", &"binky_blast")
	assert_bool(receipt.accepted).is_true()
	assert_str(String(receipt.reason)).is_equal("")
	assert_bool(engine.has_submitted(&"baby_0")).is_true()
	assert_bool(F.has_event(engine, &"action_accepted", &"binky_blast")).is_true()


func test_rejects_unknown_actor_enemy_actor_and_illegal_move() -> void:
	var engine := F.engine(1, 2)
	var t := HllBattleFixture.at(engine, &"binky_blast")
	(
		assert_str(
			String(
				(
					engine
					. submit(&"ghost", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, t)
					. reason
				)
			)
		)
		. is_equal("unknown_actor")
	)
	(
		assert_str(
			String(
				(
					engine
					. submit(&"sock_monster", 1, &"binky_blast", &"baby_0", 1.0, 1.0, false, t)
					. reason
				)
			)
		)
		. is_equal("unknown_actor")
	)
	(
		assert_str(
			String(engine.submit(&"baby_0", 1, &"sock_slam", &"baby_1", 1.0, 1.0, false, t).reason)
		)
		. is_equal("illegal_move")
	)
	(
		assert_str(String(engine.submit(&"baby_0", 1, &"", &"baby_1", 1.0, 1.0, false, t).reason))
		. is_equal("illegal_move")
	)


func test_rejects_bad_targets() -> void:
	var engine := F.engine(1, 2)
	var t := HllBattleFixture.at(engine, &"cuddle_heal")
	(
		assert_str(
			String(
				engine.submit(&"baby_0", 1, &"binky_blast", &"baby_1", 1.0, 1.0, false, t).reason
			)
		)
		. is_equal("bad_target")
	)
	(
		assert_str(
			String(
				(
					engine
					. submit(&"baby_0", 1, &"cuddle_heal", &"sock_monster", 1.0, 1.0, false, t)
					. reason
				)
			)
		)
		. is_equal("bad_target")
	)
	(
		assert_str(
			String(engine.submit(&"baby_0", 1, &"nap_shield", &"baby_1", 1.0, 1.0, false, t).reason)
		)
		. is_equal("bad_target")
	)
	(
		assert_str(
			String(
				engine.submit(&"baby_0", 1, &"binky_blast", &"nobody", 1.0, 1.0, false, t).reason
			)
		)
		. is_equal("bad_target")
	)


func test_rejects_out_of_bounds_accuracy() -> void:
	var engine := F.engine(1, 2)
	var t := HllBattleFixture.at(engine, &"binky_blast")
	for bad in [NAN, INF, -INF, -0.01, 1.01, 50.0]:
		var receipt := engine.submit(
			&"baby_0", 1, &"binky_blast", &"sock_monster", bad, 0.5, false, t
		)
		assert_str(String(receipt.reason)).is_equal("bad_accuracy")
		receipt = engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 0.5, bad, false, t)
		assert_str(String(receipt.reason)).is_equal("bad_accuracy")
	var unearned := engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 0.5, 0.5, true, t)
	assert_str(String(unearned.reason)).is_equal("bad_accuracy")
	assert_bool(engine.has_submitted(&"baby_0")).is_false()
	var edge := engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 0.85, 0.0, true, t)
	assert_bool(edge.accepted).is_true()


func test_rejects_requests_faster_than_the_chart_allows() -> void:
	var engine := F.engine(1, 2)
	var early := engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 0.9, 0.5, false, 100)
	assert_str(String(early.reason)).is_equal("too_early")
	var minimum := int(engine.move_data(&"binky_blast").length_beats * HllBattleEngine.BEAT_MSEC)
	var one_short := engine.submit(
		&"baby_0", 1, &"binky_blast", &"sock_monster", 0.9, 0.5, false, minimum - 1
	)
	assert_str(String(one_short.reason)).is_equal("too_early")
	var zero := engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 0.0, 0.5, false, 100)
	assert_bool(zero.accepted).is_true()
	var exact := engine.submit(
		&"baby_1", 1, &"binky_blast", &"sock_monster", 0.9, 0.5, false, minimum
	)
	assert_bool(exact.accepted).is_true()


func test_rejects_late_stale_future_and_backwards_clock() -> void:
	var engine := F.engine(1, 2)
	var deadline := engine.round_deadline_msec
	var late := engine.submit(
		&"baby_0", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, deadline + 1
	)
	assert_str(String(late.reason)).is_equal("late")
	var clock := engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, -1)
	assert_str(String(clock.reason)).is_equal("bad_clock")
	var future := engine.submit(
		&"baby_0", 2, &"binky_blast", &"sock_monster", 1.0, 1.0, false, 5000
	)
	assert_str(String(future.reason)).is_equal("future_round")
	var on_time := engine.submit(
		&"baby_0", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, deadline
	)
	assert_bool(on_time.accepted).is_true()
	assert_bool(F.expire(engine)).is_true()
	var stale := engine.submit(
		&"baby_1", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, deadline + 5000
	)
	assert_str(String(stale.reason)).is_equal("stale_round")


func test_duplicate_keeps_the_first_action() -> void:
	var engine := F.engine(1, 2)
	assert_bool(F.act(engine, &"baby_0", &"binky_blast").accepted).is_true()
	var second := F.act(engine, &"baby_0", &"teething_chomp")
	assert_str(String(second.reason)).is_equal("duplicate")
	assert_bool(F.expire(engine)).is_true()
	assert_int(F.events(engine, &"action_accepted").size()).is_equal(1)
	assert_bool(F.has_event(engine, &"move_used", &"binky_blast")).is_true()
	assert_bool(F.has_event(engine, &"move_used", &"teething_chomp")).is_false()


func test_downed_actor_is_rejected() -> void:
	var engine := F.engine(1, 2)
	var down := engine.fighter(&"baby_0")
	down.hp = 0
	down.downed = true
	assert_str(String(F.act(engine, &"baby_0", &"binky_blast").reason)).is_equal("downed")


func test_rejected_requests_change_nothing() -> void:
	var engine := F.engine(4, 3)
	F.act(engine, &"baby_0", &"binky_blast")
	var before := JSON.stringify(engine.snapshot())
	var log_size := engine.event_log.size()
	var t := HllBattleFixture.at(engine, &"binky_blast")
	engine.submit(&"baby_0", 1, &"binky_blast", &"sock_monster", 1.0, 1.0, false, t)
	engine.submit(&"baby_1", 1, &"ghost_move", &"sock_monster", 1.0, 1.0, false, t)
	engine.submit(&"baby_1", 1, &"binky_blast", &"sock_monster", NAN, 1.0, false, t)
	engine.submit(&"baby_1", 9, &"binky_blast", &"sock_monster", 1.0, 1.0, false, t)
	assert_str(JSON.stringify(engine.snapshot())).is_equal(before)
	assert_int(engine.event_log.size()).is_equal(log_size)


func test_nothing_is_accepted_after_the_battle_ends() -> void:
	var engine := F.engine(1, 1)
	engine.fighter(&"sock_monster").hp = 1
	assert_bool(F.play(engine, &"baby_0", &"binky_blast")).is_true()
	assert_str(String(engine.outcome)).is_equal("won")
	assert_str(String(F.act(engine, &"baby_0", &"binky_blast").reason)).is_equal("wrong_phase")
	assert_bool(engine.tick(999999)).is_false()
	assert_array(engine.legal_moves(&"baby_0")).is_empty()


# --- Round timing and order --------------------------------------------------


func test_round_waits_for_everyone_until_the_deadline() -> void:
	var engine := F.engine(1, 2)
	F.act(engine, &"baby_0", &"binky_blast")
	assert_bool(engine.tick(5000)).is_false()
	assert_int(engine.round_number).is_equal(1)
	F.act(engine, &"baby_1", &"binky_blast")
	assert_bool(engine.tick(5000)).is_true()
	assert_int(engine.round_number).is_equal(2)
	assert_int(engine.round_started_msec).is_equal(5000)
	assert_int(engine.round_deadline_msec).is_equal(25000)


func test_deadline_resolves_with_partial_submissions() -> void:
	var engine := F.engine(1, 3)
	F.act(engine, &"baby_1", &"binky_blast")
	assert_bool(engine.tick(engine.round_deadline_msec - 1)).is_false()
	assert_bool(engine.tick(engine.round_deadline_msec)).is_true()
	assert_int(F.events(engine, &"idle", 1).size()).is_equal(2)


func test_clock_going_backwards_is_ignored() -> void:
	var engine := F.engine(1, 1)
	F.act(engine, &"baby_0", &"binky_blast")
	assert_bool(engine.tick(-50)).is_false()
	assert_int(engine.round_number).is_equal(1)


func test_party_order_rotates_each_round() -> void:
	var engine := F.engine(1, 3)
	for _r in 3:
		for id in engine.party_ids():
			F.act(engine, id, &"binky_blast")
		assert_bool(engine.tick(engine.round_started_msec + 5000)).is_true()
	for r in 3:
		var order: Array[StringName] = []
		for event in F.events(engine, &"move_used", r + 1):
			if String(event["actor"]).begins_with("baby_"):
				order.append(event["actor"])
		var expected: Array[StringName] = []
		for i in 3:
			expected.append(StringName("baby_%d" % ((i + r) % 3)))
		assert_array(order).is_equal(expected)


# --- Idle players ------------------------------------------------------------


func test_idle_player_goes_away_and_stops_holding_the_round() -> void:
	var engine := F.engine(1, 2)
	F.act(engine, &"baby_0", &"binky_blast")
	assert_bool(F.expire(engine)).is_true()
	assert_int(engine.fighter(&"baby_1").idle_streak).is_equal(1)
	assert_bool(engine.fighter(&"baby_1").away).is_false()
	F.act(engine, &"baby_0", &"binky_blast")
	assert_bool(F.expire(engine)).is_true()
	assert_bool(engine.fighter(&"baby_1").away).is_true()
	assert_bool(F.has_event(engine, &"away")).is_true()
	assert_array(engine.expected_ids()).is_equal([&"baby_0"])
	# Round 3: baby_0 alone completes the round without waiting for the deadline.
	assert_bool(F.play(engine, &"baby_0", &"binky_blast")).is_true()
	assert_int(engine.round_number).is_equal(4)


func test_away_player_returns_by_acting() -> void:
	var engine := F.engine(1, 2)
	F.expire(engine)
	F.expire(engine)
	assert_bool(engine.fighter(&"baby_1").away).is_true()
	assert_bool(F.act(engine, &"baby_1", &"binky_blast").accepted).is_true()
	assert_bool(engine.fighter(&"baby_1").away).is_false()
	assert_int(engine.fighter(&"baby_1").idle_streak).is_equal(0)
	assert_bool(F.has_event(engine, &"returned")).is_true()
	assert_array(engine.expected_ids()).is_equal([&"baby_1"])


func test_acting_resets_the_idle_streak() -> void:
	var engine := F.engine(1, 2)
	F.expire(engine)
	assert_int(engine.fighter(&"baby_0").idle_streak).is_equal(1)
	F.act(engine, &"baby_0", &"binky_blast")
	F.act(engine, &"baby_1", &"binky_blast")
	engine.tick(engine.round_started_msec + 5000)
	assert_int(engine.fighter(&"baby_0").idle_streak).is_equal(0)
	assert_bool(engine.fighter(&"baby_0").away).is_false()


func test_everyone_away_still_advances_on_the_deadline() -> void:
	var engine := F.engine(1, 2)
	F.expire(engine)
	F.expire(engine)
	assert_array(engine.expected_ids()).is_empty()
	assert_bool(engine.tick(engine.round_started_msec + 1)).is_false()
	assert_bool(engine.tick(engine.round_deadline_msec)).is_true()
	assert_int(engine.round_number).is_equal(4)


func test_idle_defense_is_worse_than_a_good_dodge() -> void:
	var foe := F.plain_enemy([HllBattleData.move(&"sock_slam")])
	var wait := F.make_move(&"m_wait", HllMove.Kind.BUFF, 0, HllMove.Target.SELF)
	var dodged := F.custom([wait], {}, 1, foe)
	F.act(dodged, &"baby_0", &"m_wait", &"", 0.0, 1.0)
	dodged.tick(1000)
	var idle := F.custom([wait], {}, 1, foe)
	F.expire(idle)
	var dodge_hit := int(F.events(dodged, &"damage")[0]["amount"])
	var idle_hit := int(F.events(idle, &"damage")[0]["amount"])
	assert_int(dodge_hit).is_equal(3)
	assert_int(idle_hit).is_equal(16)


# --- Party scaling -----------------------------------------------------------


func test_enemy_hp_scales_with_party_size() -> void:
	var expected := [100, 155, 210, 265, 320, 375]
	for size in range(1, 7):
		assert_int(HllBattleEngine.scaled_enemy_hp(100, size)).is_equal(expected[size - 1])
	assert_int(HllBattleEngine.scaled_enemy_hp(100, 0)).is_equal(100)
	for size in range(1, 7):
		var engine := F.engine(1, size)
		assert_int(engine.fighter(&"sock_monster").hp).is_equal(
			HllBattleEngine.scaled_enemy_hp(140, size)
		)


func test_large_parties_face_more_enemy_attacks() -> void:
	var counts := [0, 0, 0, 1, 1, 1]
	for size in range(1, 7):
		assert_int(HllBattleEngine.extra_enemy_attacks(size)).is_equal(counts[size - 1])
		var engine := F.engine(3, size)
		F.expire(engine)
		var enemy_moves := 0
		for event in F.events(engine, &"move_used", 1):
			if event["actor"] == &"sock_monster":
				enemy_moves += 1
		assert_int(enemy_moves).is_equal(1 + counts[size - 1])


func test_six_players_can_all_act_in_one_round() -> void:
	var engine := F.engine(8, 6)
	for id in engine.party_ids():
		assert_bool(F.act(engine, id, &"binky_blast").accepted).is_true()
	assert_bool(engine.tick(5000)).is_true()
	assert_int(F.events(engine, &"move_used", 1).size()).is_greater_equal(7)
	assert_array(engine.check_invariants()).is_empty()


# --- Determinism -------------------------------------------------------------


func _scripted(seed_value: int) -> HllBattleEngine:
	var engine := F.engine(seed_value, 3)
	for r in 6:
		if engine.phase != HllBattleEngine.Phase.PLANNING:
			break
		F.act(engine, &"baby_0", &"binky_blast", &"", 0.9)
		F.act(engine, &"baby_1", &"diaper_bomb", &"", 0.7)
		if r % 2 == 0:
			F.act(engine, &"baby_2", &"tantrum_wail", &"", 0.8)
		engine.tick(engine.round_started_msec + 6000)
		engine.tick(engine.round_deadline_msec)
	return engine


func test_same_seed_and_inputs_give_the_same_log() -> void:
	var one := _scripted(123)
	var two := _scripted(123)
	assert_array(one.event_log).is_equal(two.event_log)
	assert_int(one.log_digest()).is_equal(two.log_digest())
	assert_str(JSON.stringify(one.result())).is_equal(JSON.stringify(two.result()))


func test_other_seeds_change_the_log() -> void:
	var digests := {}
	for s in 12:
		digests[_scripted(s).log_digest()] = true
	assert_int(digests.size()).is_greater(8)
