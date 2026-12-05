extends GdUnitTestSuite
## The game's household front: the requests a co-op client may send (schema, phase and the
## baby it plays), the host's handling of them, the bedtime verdict, the save it starts from
## and what a client shows.

const HOST_BABY: StringName = &"peer_1"
const CLIENT_BABY: StringName = &"peer_2"
const PEERS: Dictionary = {1: {"pid": 1}, 2: {"pid": 2}}
const OWNERS: Dictionary = {&"peer_1": 1, &"peer_2": 2}

var _campaign: CampaignState
var _habits: HllMemory
var _front: HllHomeFront


func before_test() -> void:
	_campaign = CampaignState.new()
	_campaign.rng_seed = 11
	_habits = HllMemory.new(HllLoopRules.habit_config())
	_front = HllHomeFront.new(Net)
	_front.coop = true
	assert_str(_front.begin(_campaign, _habits, [HOST_BABY, CLIENT_BABY], HOST_BABY)).is_empty()
	_front.seat(PEERS, OWNERS)


func after_test() -> void:
	Net.leave()


func _act_payload(verb: String, extra: Dictionary = {}) -> Dictionary:
	var payload := {"actor": String(CLIENT_BABY), "id": "c1", "verb": verb, "x": 280.0, "y": 340.0}
	payload.merge(extra, true)
	return payload


# --- the request specs ---------------------------------------------------------------


func test_a_house_request_must_have_the_right_shape() -> void:
	var spec := _front._act_spec()
	assert_str(spec.check_payload(_act_payload("take", {"kind": "flashlight"}))).is_empty()
	for bad: Dictionary in [
		{"actor": "peer_2", "id": "c1", "verb": "take", "x": 1.0},
		_act_payload("take", {"surprise": true}),
		_act_payload("take", {"x": 99999.0}),
		_act_payload("take", {"actor": "Peer 2"}),
		_act_payload("take", {"id": ""}),
	]:
		assert_str(spec.check_payload(bad)).is_not_empty()


func test_a_player_may_only_act_for_its_own_baby() -> void:
	var spec := _front._act_spec()
	assert_bool(spec.owner_check.call(2, String(CLIENT_BABY))).is_true()
	assert_bool(spec.owner_check.call(2, String(HOST_BABY))).is_false()
	assert_bool(spec.owner_check.call(9, String(CLIENT_BABY))).is_false()
	assert_bool(spec.owner_check.call(2, 42)).is_false()


func test_each_request_is_tied_to_its_phases_and_a_running_game() -> void:
	assert_array(_front._act_spec().phases).is_equal(HllHomeFront.HOUSE_PHASES)
	assert_array(_front._seen_spec().phases).is_equal(HllHomeFront.SEEN_PHASES)
	assert_array(_front._bedtime_spec().phases).is_equal(HllHomeFront.BEDTIME_PHASES)
	for spec: HllActionSpec in [_front._act_spec(), _front._seen_spec(), _front._bedtime_spec()]:
		assert_bool(spec.require_running).is_true()
		assert_str(spec.owner_field).is_equal("actor")


func test_the_host_refuses_a_house_request_when_no_game_runs() -> void:
	assert_int(Net.host(25100 + randi() % 90)).is_equal(OK)
	_front.register(Net)
	var refusals: Array[String] = []
	Net.action_rejected.connect(
		func(_kind: StringName, reason: String) -> void: refusals.append(reason)
	)
	assert_bool(Net.request_action(HllHomeFront.ACT_KIND, _act_payload("take"))).is_false()
	assert_array(refusals).contains(["no game is running"])


# --- the host's handlers ---------------------------------------------------------------


func test_the_host_runs_a_clients_request_for_its_baby_and_answers_it() -> void:
	var payload := _act_payload(
		"take", {"kind": "flashlight", "at": "flashlight", "x": 470.0, "y": 175.0}
	)
	_front.host.place(CLIENT_BABY, Vector2(470, 175))
	assert_bool(_front._on_act(2, payload)).is_true()
	assert_int(payload["peer"]).is_equal(2)
	assert_bool(payload["answer"]["ok"]).is_true()
	assert_bool(_campaign.has_flag(&"has_flashlight")).is_true()
	assert_array(_front.host.snapshot(CLIENT_BABY)["held"]).contains(["flashlight"])
	assert_array(_front.host.snapshot(HOST_BABY)["held"]).is_empty()


func test_a_refused_request_is_answered_and_changes_nothing() -> void:
	var before: Variant = HllSaveCodec.plain_data(_front.host.engine.to_dict())
	var payload := _act_payload("break_vase", {"at": "vase"})
	assert_bool(_front._on_act(2, payload)).is_true()
	assert_bool(payload["answer"]["ok"]).is_false()
	assert_str(payload["answer"]["reason"]).is_not_empty()
	assert_dict(HllSaveCodec.plain_data(_front.host.engine.to_dict())).is_equal(before)


func test_feeding_the_dog_practises_the_dog_habit() -> void:
	_front.host.place(CLIENT_BABY, Vector2(2150, 120))
	var take := _act_payload(
		"take", {"kind": "cookie", "at": "cookie_jar", "x": 2150.0, "y": 120.0}
	)
	_front._on_act(2, take)
	_front.host.place(CLIENT_BABY, Vector2(1760, 345))
	var feed := _act_payload(
		"feed_dog", {"id": "c2", "kind": "cookie", "at": "dog", "x": 1760.0, "y": 345.0}
	)
	_front._on_act(2, feed)
	assert_bool(feed["answer"]["ok"]).is_true()
	assert_bool(_habits.has_memory(HllLoopRules.HABIT_DOG)).is_true()
	assert_bool(_campaign.has_flag(&"dog_friend")).is_true()


func test_a_teleport_claim_does_not_get_a_baby_out_at_bedtime() -> void:
	assert_bool(_front.enter_phase(Phase.Id.SUNSET, 0).ok()).is_true()
	assert_str(_front.bedtime_report(HOST_BABY, HllHouseLayout.FRONT_DOOR, true)).is_empty()
	assert_str(_front.bedtime_report(HOST_BABY, HllHouseLayout.FRONT_DOOR, true)).is_equal(
		"already reported"
	)
	assert_bool(_front.bedtime_settled()).is_false()
	assert_str(_front.bedtime_report(CLIENT_BABY, HllHouseLayout.FRONT_DOOR, true)).is_empty()
	assert_bool(_front.bedtime_settled()).is_true()
	assert_bool(_campaign.has_flag(&"bedtime_caught")).is_true()


func test_one_baby_that_really_got_out_is_enough_for_the_night() -> void:
	assert_bool(_front.enter_phase(Phase.Id.SUNSET, 0).ok()).is_true()
	for i in HllHouseholdTuning.load_default().climb_steps:
		_front.advance(1.0)
		var climb := _act_payload("climb", {"id": "k%d" % i, "at": "crib"})
		_front._on_act(2, climb)
		assert_bool(climb["answer"]["ok"]).is_true()
	_front.host.place(CLIENT_BABY, HllHouseLayout.FRONT_DOOR)
	_front.bedtime_report(CLIENT_BABY, HllHouseLayout.FRONT_DOOR, true)
	_front.bedtime_report(HOST_BABY, HllHouseLayout.BABY_START, false)
	assert_bool(_campaign.has_flag(&"bedtime_caught")).is_false()
	assert_bool(_habits.has_memory(HllLoopRules.HABIT_SNEAK)).is_true()


func test_the_household_clock_only_moves_with_the_game() -> void:
	var start := _front.household_msec()
	_front.advance(0.5)
	_front.advance(-3.0)
	assert_int(_front.household_msec()).is_equal(start + 500)


# --- starting from a save ----------------------------------------------------------------


func test_a_saved_household_of_the_day_before_carries_on() -> void:
	_front.enter_phase(Phase.Id.SUNSET, 0)
	_front.enter_phase(Phase.Id.DAWN, 0)
	_front.enter_phase(Phase.Id.RESULT, 0)
	var saved := {
		"household": _front.host.engine.to_dict(), "items": _front.host.engine.ledger.to_dict()
	}
	var next := HllHomeFront.new(Net)
	var campaign := CampaignState.new()
	campaign.day_index = 1
	assert_str(next.begin(campaign, _habits, [HOST_BABY, CLIENT_BABY], HOST_BABY, saved)).is_empty()
	assert_bool(next.enter_phase(Phase.Id.DAY, 1).ok()).is_true()


func test_a_save_from_another_day_starts_a_new_household_on_the_right_day() -> void:
	var saved := {
		"household": _front.host.engine.to_dict(), "items": _front.host.engine.ledger.to_dict()
	}
	var next := HllHomeFront.new(Net)
	var campaign := CampaignState.new()
	campaign.day_index = 5
	assert_str(next.begin(campaign, _habits, [HOST_BABY, CLIENT_BABY], HOST_BABY, saved)).contains(
		"another day"
	)
	assert_int(next.host.engine.day).is_equal(5)


func test_a_save_for_other_babies_is_refused_with_a_reason() -> void:
	var saved := {
		"household": _front.host.engine.to_dict(), "items": _front.host.engine.ledger.to_dict()
	}
	var next := HllHomeFront.new(Net)
	assert_str(next.begin(CampaignState.new(), _habits, [&"ana"], &"ana", saved)).is_not_empty()
	assert_array(next.host.babies()).is_equal([&"ana"])


# --- a client ---------------------------------------------------------------------------


func test_a_client_shows_only_its_own_view_and_answers() -> void:
	var client := HllHomeFront.new(Net)
	client.begin_client(CampaignState.new(), CLIENT_BABY)
	var views := _front.host.snapshots()
	assert_bool(client.on_net_event(HllHomeFront.VIEW_KIND, {"views": views, "at": 0})).is_true()
	assert_dict(client.link.view).is_equal(views[String(CLIENT_BABY)])
	var answers: Array[String] = []
	client.link.answered.connect(func(id: String, _a: Dictionary) -> void: answers.append(id))
	client.on_net_event(HllHomeFront.ACT_KIND, {"peer": 999, "id": "r1", "answer": {}})
	assert_array(answers).is_empty()
	assert_bool(client.on_net_event(&"something_else", {})).is_false()


func test_a_helper_without_a_baby_is_told_so_at_once() -> void:
	var helper := HllHomeFront.new(Net)
	helper.begin_client(CampaignState.new(), &"")
	var answers: Array[Dictionary] = []
	helper.link.request(
		&"take", {"kind": "cookie"}, Vector2.ZERO, func(a: Dictionary) -> void: answers.append(a)
	)
	assert_int(answers.size()).is_equal(1)
	assert_bool(answers[0]["ok"]).is_false()


func test_the_dog_forgets_in_the_household_when_the_campaign_says_so() -> void:
	_front.host.engine.dog_friend = true
	_campaign.set_q(&"dog_friend", false)
	_front.adopt_campaign()
	assert_bool(_front.host.engine.dog_friend).is_false()


func test_a_clients_position_report_moves_its_baby_no_faster_than_a_walk() -> void:
	var spec := _front._position_spec()
	var payload := {"actor": String(CLIENT_BABY), "x": 2850.0, "y": 330.0}
	assert_str(spec.check_payload(payload)).is_empty()
	assert_str(spec.check_payload({"actor": String(CLIENT_BABY), "x": "far"})).is_not_empty()
	assert_bool(spec.owner_check.call(2, String(HOST_BABY))).is_false()
	var start := _front.host.position_of(CLIENT_BABY)
	assert_bool(_front._on_position(2, payload)).is_true()
	var moved := _front.host.position_of(CLIENT_BABY)
	assert_float(moved.distance_to(start)).is_less_equal(HllHouseHost.POSITION_SLACK + 0.01)


func test_a_client_reports_its_position_a_few_times_a_second_at_most() -> void:
	var client := HllHomeFront.new(Net)
	client.begin_client(CampaignState.new(), CLIENT_BABY)
	client.link.report_position(Vector2(300, 300))
	assert_int(client._position_at).is_equal(0)
	client.advance(0.1)
	client.link.report_position(Vector2(310, 300))
	assert_int(client._position_at).is_equal(0)
	client.advance(0.4)
	client.link.report_position(Vector2(320, 300))
	assert_int(client._position_at).is_equal(500)
