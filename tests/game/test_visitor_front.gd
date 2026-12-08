extends GdUnitTestSuite
## The visiting neighbour in the game (D243): the day's plan brings them, a wave or a prank is a
## deed they remember and answer with a line, and a co-op client sees the same neighbour from
## the host's view.

const HOST_BABY: StringName = &"peer_1"
const CLIENT_BABY: StringName = &"peer_2"
const PEERS: Dictionary = {1: {"pid": 1}, 2: {"pid": 2}}
const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")
const OWNERS: Dictionary = {&"peer_1": 1, &"peer_2": 2}

var _campaign: CampaignState
var _world: HllWorldFront
var _front: HllHomeFront


func before_test() -> void:
	_campaign = CampaignState.new()
	_campaign.rng_seed = 11
	_world = HllWorldFront.new()
	_world.begin(_campaign, HllVariety.new())
	_front = HllHomeFront.new(Net)
	_front.coop = true
	_front.visitor = _world.visitor
	var habits := HllMemory.new(HllLoopRules.habit_config())
	assert_str(_front.begin(_campaign, habits, [HOST_BABY, CLIENT_BABY], HOST_BABY)).is_empty()
	_front.seat(PEERS, OWNERS)


func after_test() -> void:
	Net.leave()


## The first day (from day 0) whose plan has a neighbour in it, started in the world.
func _visiting_day() -> int:
	for day in 60:
		_campaign.day_index = day
		_world.start_day(_campaign, null)
		if _world.visitor.present(day, 10):
			return day
	fail("no day of the first sixty has a visiting neighbour")
	return -1


## A client's wave request for its baby, standing where the neighbour stands now.
func _wave_payload(verb: String) -> Dictionary:
	var at := HllVisitor.position_at(_front.host.engine.second)
	return {"actor": String(CLIENT_BABY), "id": "w1", "verb": verb, "x": at.x, "y": at.y}


func _day_with_baby_beside(day: int) -> void:
	_front.host.engine.day = day
	_front.advance(20.0)
	var at := HllVisitor.position_at(_front.host.engine.second)
	_front.host.report_position(CLIENT_BABY, at)


func test_a_day_with_a_neighbour_in_the_plan_brings_them_with_their_name_and_a_line() -> void:
	var day := _visiting_day()
	var visitor := _world.visitor
	var id := _world.deeds.visiting()
	assert_str(String(visitor.id)).is_equal(String(id))
	assert_str(visitor.visitor_name).is_equal(String(_world.world.memory.neighbour(id)["name"]))
	assert_str(visitor.line).is_not_empty()
	var shown := visitor.view(day, HllVisitor.ARRIVAL_SECOND)
	assert_str(String(shown["line"])).is_equal(visitor.line)


func test_a_day_without_a_neighbour_has_nobody_and_a_new_game_clears_them() -> void:
	var quiet := -1
	for day in 60:
		_campaign.day_index = day
		_world.start_day(_campaign, null)
		if _world.deeds.visiting() == &"":
			quiet = day
			break
	assert_int(quiet).is_greater_equal(0)
	assert_bool(_world.visitor.present(quiet, 10)).is_false()
	_visiting_day()
	_world.begin(_campaign, HllVariety.new())
	assert_bool(_world.visitor.present(_campaign.day_index, 10)).is_false()


func test_a_wave_is_a_deed_the_neighbour_remembers_and_answers_with_a_new_line() -> void:
	var day := _visiting_day()
	var before := _world.visitor.line
	var id := _world.deeds.visiting()
	var memories := (_world.world.memory.neighbour(id)["memories"] as Array).size()
	_world.visits.note(HllVisitor.GESTURE_WAVE, CLIENT_BABY, 20, _campaign)
	assert_int((_world.world.memory.neighbour(id)["memories"] as Array).size()).is_equal(
		memories + 1
	)
	assert_bool(_world.visitor.line != before).is_true()
	var action: StringName = _world.catalogue.by_trigger[HllWorldDeeds.WAVE_TRIGGER]
	var done: Dictionary = _world.reputation.actors_data[CLIENT_BABY]["done"]
	assert_int(int(done[action])).is_equal(1)
	# The same baby waving again the same day is not a second deed, but the neighbour answers.
	_world.visits.note(HllVisitor.GESTURE_WAVE, CLIENT_BABY, 30, _campaign)
	assert_int((_world.world.memory.neighbour(id)["memories"] as Array).size()).is_equal(
		memories + 1
	)
	assert_bool(_world.visitor.present(day, 30)).is_true()


func test_a_prank_is_a_grudge_and_a_gesture_on_another_day_is_ignored() -> void:
	var day := _visiting_day()
	var id := _world.deeds.visiting()
	var memories := (_world.world.memory.neighbour(id)["memories"] as Array).size()
	_world.visits.note(HllVisitor.GESTURE_PRANK, HOST_BABY, 20, _campaign)
	assert_int((_world.world.memory.neighbour(id)["memories"] as Array).size()).is_equal(
		memories + 1
	)
	_campaign.day_index = day + 1
	var line := _world.visitor.line
	_world.visits.note(HllVisitor.GESTURE_WAVE, HOST_BABY, 20, _campaign)
	assert_str(_world.visitor.line).is_equal(line)


func test_a_clients_wave_over_the_network_request_reaches_the_host_and_the_game() -> void:
	var day := _visiting_day()
	_day_with_baby_beside(day)
	var heard: Array[StringName] = []
	_front.verb_accepted.connect(
		func(verb: StringName, baby: StringName, _kind: StringName) -> void:
			if baby == CLIENT_BABY:
				heard.append(verb)
	)
	assert_str(_front._act_spec().check_payload(_wave_payload("wave"))).is_empty()
	assert_bool(_front._on_act(2, _wave_payload("wave"))).is_true()
	assert_array(heard).is_equal([&"wave"])
	assert_str(String(_world.visitor.view(day, _front.host.engine.second)["mood"])).is_equal("fond")


func test_a_gesture_from_a_baby_that_stands_far_away_is_answered_with_a_refusal() -> void:
	var day := _visiting_day()
	_front.host.engine.day = day
	_front.advance(20.0)
	var heard: Array[StringName] = []
	_front.verb_accepted.connect(
		func(verb: StringName, _baby: StringName, _kind: StringName) -> void: heard.append(verb)
	)
	var payload := {
		"actor": String(CLIENT_BABY), "id": "w2", "verb": "prank", "x": 280.0, "y": 340.0
	}
	var asked: Dictionary = payload.duplicate()
	assert_bool(_front._on_act(2, asked)).is_true()
	assert_bool(bool(asked["answer"]["ok"])).is_false()
	assert_array(heard).is_empty()
	assert_str(String(_world.visitor.view(day, _front.host.engine.second)["mood"])).is_equal("calm")


## Co-op replication: the host's view of the neighbour reaches the client's link, and the
## client's scene shows the mood the host decided.
func test_a_client_sees_the_neighbour_the_host_placed_and_their_mood() -> void:
	var day := _visiting_day()
	_day_with_baby_beside(day)
	assert_bool(_front._on_act(2, _wave_payload("wave"))).is_true()
	var client := HllHomeFront.new(Net)
	client.begin_client(CampaignState.new(), CLIENT_BABY)
	var views := _front.host.snapshots()
	assert_bool(client.on_net_event(HllHomeFront.VIEW_KIND, {"views": views, "at": 0})).is_true()
	var shown := client.link.view["visitor"] as Dictionary
	assert_dict(shown).is_equal(views[String(CLIENT_BABY)]["visitor"])
	assert_str(String(shown["mood"])).is_equal("fond")
	assert_str(String(shown["name"])).is_equal(_world.visitor.visitor_name)
	# The host's own baby sees the same neighbour in the same place.
	assert_dict(views[String(HOST_BABY)]["visitor"]).is_equal(shown)
	var scene: HllHousehold = auto_free(HOUSE_SCENE.instantiate())
	scene.auto_start = false
	add_child(scene)
	scene.link = client.link
	scene.start_day()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(scene.neighbour.visible).is_true()
	assert_str(String(scene.neighbour.mood)).is_equal("fond")
	assert_str(scene.neighbour.title).is_equal(_world.visitor.visitor_name)


func test_a_scene_ignores_a_view_of_the_neighbour_that_is_damaged() -> void:
	var client := HllHomeFront.new(Net)
	client.begin_client(CampaignState.new(), CLIENT_BABY)
	var scene: HllHousehold = auto_free(HOUSE_SCENE.instantiate())
	scene.auto_start = false
	add_child(scene)
	scene.link = client.link
	scene.start_day()
	var good := {"id": "nbr_1", "name": "N", "x": 2400.0, "y": 400.0, "mood": "calm", "line": ""}
	var damaged: Array[Dictionary] = [
		{},
		{"id": "nbr_1"},
		{"id": 5, "name": "N", "x": 1.0, "y": 1.0, "mood": "calm", "line": ""},
		{"id": "nbr_1", "name": "N", "x": "far", "y": 1.0, "mood": "calm", "line": ""},
		{"id": "nbr_1", "name": "N", "x": NAN, "y": 1.0, "mood": "calm", "line": ""},
		{"id": "nbr_1", "name": "N", "x": 1.0, "y": 1.0, "mood": "furious", "line": ""},
	]
	client.link.receive_view({"visitor": good})
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(scene.neighbour.visible).is_true()
	for view in damaged:
		client.link.receive_view({"visitor": view})
		await get_tree().physics_frame
		await get_tree().physics_frame
		assert_bool(scene.neighbour.visible).is_false()


func test_a_game_resumed_mid_day_keeps_the_neighbours_mood_and_line() -> void:
	var day := _visiting_day()
	_world.visitor.react(HllVisitor.GESTURE_PRANK, day, 20)
	_world.visitor.say("Not again!", 20)
	var saved := _world.state()
	assert_str(HllSchema.validate(saved, HllWorldSections.state_spec())).is_empty()
	var resumed := HllWorldFront.new()
	_campaign.day_index = day
	resumed.begin(_campaign, HllVariety.new(), saved)
	assert_str(resumed.start_day(_campaign, null)).is_empty()
	var shown := resumed.visitor.view(day, 25)
	assert_str(String(shown["mood"])).is_equal("annoyed")
	assert_str(String(shown["line"])).is_equal("Not again!")
	assert_bool(resumed.state()["world"].has("visitor")).is_true()


func test_a_save_without_a_visitor_field_resumes_with_a_calm_neighbour() -> void:
	var day := _visiting_day()
	var saved := _world.state()
	(saved["world"] as Dictionary).erase("visitor")
	var resumed := HllWorldFront.new()
	_campaign.day_index = day
	resumed.begin(_campaign, HllVariety.new(), saved)
	assert_str(resumed.start_day(_campaign, null)).is_empty()
	assert_str(String(resumed.visitor.view(day, 10)["mood"])).is_equal("calm")
