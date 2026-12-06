extends GdUnitTestSuite
## A co-op boss night over real sockets (D200 to D202): the host runs a hand-designed boss through
## HllFoe and HllNetBattle, the boss names the fight sequence of each round, the client learns it
## from the replicated view, plays it with a skill its body state lends and the host replays the
## log. The boss is ticked through HllBossBattle, so it plans every next round.

const SKILL: StringName = &"diaper_barrage"
const BOSS: StringName = &"mismatched_sock_monster"

var _clock: HllFakeClock
var _rig: HllTestRig
var _foe: HllFoe
var _host: HllNetBattle
var _client: HllNetBattle
var _client_foe: HllFoe


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


func _seat(index: int, moves: Array[StringName]) -> HllBattleParticipant:
	return HllBattleParticipant.make(StringName("baby_%d" % index), "Baby %d" % index, 80, moves)


## A host and one client at night, fighting the sock boss. The client's baby holds a lent skill.
func _night() -> void:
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
	var seats: Array[HllBattleParticipant] = [
		_seat(0, [&"binky_blast", &"tantrum_wail"]), _seat(1, [SKILL, &"binky_blast"])
	]
	var arena := HllBattleSections.new()
	var setup := HllBossBattle.Setup.create(
		9,
		seats,
		HllBossData.boss(BOSS),
		arena.bosses,
		HllNovelty.new(),
		HllUnlocks.new(),
		HllContent.shared()
	)
	setup.round_msec = 600000
	_foe = HllFoe.start_boss(setup)
	assert_str(String(_foe.error)).is_empty()
	_host.foe = _foe
	_host.sequence_seed = 77
	_host.sequence_history = arena.sequences
	var owners: Dictionary = {1: &"baby_0", _rig.client_nets[0].local_pid: &"baby_1"}
	assert_str(_host.begin(_foe.engine, owners, &"night_boss")).is_empty()
	_client_foe = HllFoe.for_client(BOSS)
	_client.sequence_seed = 77
	_clock.now_msec = _foe.engine.round_started_msec + 60000
	assert_bool(await _rig.wait_until(_client_has_foe)).is_true()


func _client_has_foe() -> bool:
	return _client_view().has("foe")


func _client_round_is(round_no: int) -> bool:
	return _client_view().has("foe") and int(_client_view()["foe"]["round"]) == round_no


func _used(move_id: StringName) -> bool:
	for event in _foe.engine.event_log:
		if event["type"] == &"move_used" and event["ref"] == move_id:
			return true
	return false


func _client_view() -> Dictionary:
	return _rig.client_nets[0].replication.data(HllNetBattle.DOMAIN)


## The client's plan for its lent skill this round, shaped by the boss as the client sees it.
func _client_plan() -> Dictionary:
	var round_no := int(_client_view()["round"])
	var plan := HllSequenceDirector.plan_for_seat(
		77, round_no, &"baby_1", int(HllBattleData.move(SKILL).kind)
	)
	return _client_foe.shape_plan(plan, round_no)


func _perfect(plan: Dictionary) -> Array:
	var sequence := HllSequenceDirector.build(plan, HllSequenceDirector.party_for(&"baby_1"))
	HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
	return sequence.finish()["events"]


func test_the_client_learns_the_boss_and_its_sequence_from_the_view() -> void:
	await _night()
	assert_str(HllSchema.validate(_client_view(), HllNetBattle.view_spec())).is_empty()
	assert_bool(_client_foe.apply_view(_client_view()["foe"])).is_true()
	assert_bool(_client_foe.is_ready()).is_true()
	assert_str(_client_foe.enemy.display_name).is_equal(_foe.enemy.display_name)
	var asked := _foe.sequence_for(1)
	assert_bool(HllSequenceRegistry.has(asked)).is_true()
	assert_str(String(_client_foe.sequence_for(1))).is_equal(String(asked))
	# Both peers plan the same pattern for the lent skill: the boss's kind, the director's seed.
	var host_plan := _host.sequence_plan_for(&"baby_1", SKILL, 1)
	assert_dict(_client_plan()).is_equal(host_plan)
	assert_str(String(host_plan["kind"])).is_equal(String(asked))
	assert_object(_client_foe.defense_move(_client_view()["intent"])).is_not_null()


func test_a_lent_skill_played_as_the_boss_sequence_is_replayed_and_used() -> void:
	await _night()
	_client_foe.apply_view(_client_view()["foe"])
	var plan := _client_plan()
	var kind := StringName(plan["kind"])
	if kind == HllRhythmSequence.KIND:
		# The sock boss starts on its first listed sequence, which is not the rhythm lanes.
		fail("the boss asked for the rhythm lanes in round 1")
		return
	assert_bool(_client.request_sequence(1, SKILL, BOSS, kind, _perfect(plan))).is_true()
	assert_bool(await _rig.wait_until(_foe.engine.has_submitted.bind(&"baby_1"))).is_true()
	assert_int(_host.sequence_history.seen.size()).is_equal(1)
	# The host's own seat acts, and the round resolves through the boss.
	var receipt := _foe.engine.submit(
		&"baby_0", 1, &"binky_blast", BOSS, 0.8, 0.8, false, _clock.now_msec
	)
	assert_bool(receipt.accepted).is_true()
	_host.tick()
	assert_int(_foe.engine.round_number).is_equal(2)
	assert_bool(_used(SKILL)).is_true()
	# The boss planned round 2 and the client sees it.
	assert_int(_foe.boss.plan.round_number).is_equal(2)
	assert_bool(await _rig.wait_until(_client_round_is.bind(2))).is_true()
	_client_foe.apply_view(_client_view()["foe"])
	assert_str(String(_client_foe.sequence_for(2))).is_equal(String(_foe.sequence_for(2)))
	assert_str(String(_foe.sequence_for(2))).is_not_equal(String(kind))


func test_the_director_kind_is_refused_when_the_boss_asked_for_another() -> void:
	await _night()
	var asked := _foe.sequence_for(1)
	var own := HllSequenceDirector.plan_for_seat(
		77, 1, &"baby_1", int(HllBattleData.move(SKILL).kind)
	)
	var other: StringName = &""
	for kind in HllSequenceRegistry.kinds():
		if kind != asked and kind != HllRhythmSequence.KIND:
			other = kind
			break
	own["kind"] = other
	var refused: Array[String] = []
	_rig.client_nets[0].action_rejected.connect(
		func(_k: StringName, reason: String) -> void: refused.append(reason)
	)
	_client.request_sequence(1, SKILL, BOSS, other, _perfect(own))
	assert_bool(await _rig.wait_until(func() -> bool: return not refused.is_empty())).is_true()
	assert_str(refused[0]).is_equal("wrong sequence kind for this move")
	assert_bool(_foe.engine.has_submitted(&"baby_1")).is_false()


func test_a_damaged_foe_view_is_refused_by_the_view_check() -> void:
	await _night()
	var view := _client_view().duplicate(true)
	view["foe"]["sequence"] = "x".repeat(40)
	assert_str(HllSchema.validate(view, HllNetBattle.view_spec())).is_not_empty()
	var bad := _client_view().duplicate(true)
	bad["foe"]["defense"]["chart"] = [{"beat": -1.0, "lane": 9}]
	assert_str(HllSchema.validate(bad, HllNetBattle.view_spec())).is_not_empty()
	assert_bool(HllFoe.for_client(BOSS).apply_view({})).is_false()
