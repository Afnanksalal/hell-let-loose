extends GdUnitTestSuite
## The visiting neighbour (D243): the route and the mood in HllVisitor, the host's check of a
## wave or a prank, the view it gives, and the figure in the house scene.

const BABY: StringName = &"ana"
const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")

var _now: Array[int] = [0]
var _host: HllHouseHost
var _visitor: HllVisitor
var _ids: int = 0


func before_test() -> void:
	_now[0] = 0
	_ids = 0
	_visitor = HllVisitor.new()
	assert_str(_visitor.arrive(&"nbr_hedge", "Mr. Hedgewick", 0)).is_empty()
	_host = HllHouseHost.new(func() -> int: return _now[0])
	assert_str(_host.setup(7, [BABY])).is_empty()
	_host.visitor = _visitor


func _walk_to_visitor(seconds: int) -> void:
	_now[0] = seconds * 1000
	_host.tick()
	_host.report_position(BABY, HllVisitor.position_at(_host.engine.second))


func _gesture(verb: String) -> HllHouseholdResult:
	_ids += 1
	return _host.act(BABY, {"id": "v%d" % _ids, "verb": verb})


# --- the route and the mood ----------------------------------------------------------------


func test_the_neighbour_walks_the_route_from_the_door_and_back() -> void:
	var first: Array = HllVisitor.ROUTE[0]
	var last: Array = HllVisitor.ROUTE[HllVisitor.ROUTE.size() - 1]
	assert_vector(HllVisitor.position_at(0)).is_equal(first[1])
	assert_vector(HllVisitor.position_at(int(last[0]))).is_equal(last[1])
	var between := HllVisitor.position_at(3)
	assert_vector(between).is_not_equal(first[1])
	assert_float(between.distance_to(HllVisitor.ROUTE[1][1])).is_less(
		(first[1] as Vector2).distance_to(HllVisitor.ROUTE[1][1])
	)
	assert_vector(HllVisitor.position_at(-1)).is_equal(Vector2.INF)
	assert_vector(HllVisitor.position_at(int(last[0]) + 1)).is_equal(Vector2.INF)


func test_the_neighbour_is_in_the_house_only_on_their_day_and_until_sunset() -> void:
	var last := int(HllVisitor.ROUTE[HllVisitor.ROUTE.size() - 1][0])
	assert_bool(_visitor.present(0, 0)).is_true()
	assert_bool(_visitor.present(0, last)).is_true()
	assert_bool(_visitor.present(0, last + 1)).is_false()
	assert_bool(_visitor.present(1, 10)).is_false()
	assert_bool(_visitor.present(0, -1)).is_false()
	_visitor.leave()
	assert_bool(_visitor.present(0, 10)).is_false()
	assert_dict(_visitor.view(0, 10)).is_empty()


func test_a_neighbour_who_cannot_be_shown_does_not_visit() -> void:
	var fresh := HllVisitor.new()
	for bad: Array in [
		[&"", "Mr. Hedgewick", 0],
		[&"nbr", "", 0],
		[&"nbr", "   ", 0],
		[&"nbr", "x".repeat(HllVisitor.MAX_NAME + 1), 0],
		[&"nbr", "Mr {name}", 0],
		[&"nbr", "[b]Bold[/b]", 0],
		[&"nbr", "Line\nBreak", 0],
		[&"nbr", "Mr. Hedgewick", -1],
	]:
		assert_str(fresh.arrive(bad[0], bad[1], bad[2])).is_not_empty()
		assert_bool(fresh.present(0, 5)).is_false()


func test_a_wave_makes_the_neighbour_fond_and_a_prank_annoyed_for_a_while() -> void:
	assert_str(_visitor.react(HllVisitor.GESTURE_WAVE, 0, 10)).is_empty()
	assert_str(String(_visitor.view(0, 12)["mood"])).is_equal("fond")
	assert_str(String(_visitor.view(0, 10 + HllVisitor.MOOD_SECONDS)["mood"])).is_equal("fond")
	assert_str(String(_visitor.view(0, 11 + HllVisitor.MOOD_SECONDS)["mood"])).is_equal("calm")
	assert_str(_visitor.react(HllVisitor.GESTURE_PRANK, 0, 20)).is_empty()
	assert_str(String(_visitor.view(0, 21)["mood"])).is_equal("annoyed")


func test_a_reaction_the_neighbour_cannot_have_is_refused() -> void:
	assert_str(_visitor.react(&"hug", 0, 10)).is_not_empty()
	assert_str(_visitor.react(HllVisitor.GESTURE_WAVE, 1, 10)).is_not_empty()
	assert_str(_visitor.react(HllVisitor.GESTURE_WAVE, 0, 999)).is_not_empty()
	assert_str(String(_visitor.view(0, 10)["mood"])).is_equal("calm")


func test_a_line_is_said_for_a_while_and_a_bad_line_is_ignored() -> void:
	assert_bool(_visitor.say("Lovely hedge weather.", 10)).is_true()
	assert_str(String(_visitor.view(0, 12)["line"])).is_equal("Lovely hedge weather.")
	assert_str(String(_visitor.view(0, 11 + HllVisitor.LINE_SECONDS)["line"])).is_empty()
	for bad in ["", "   ", "x".repeat(HllVisitor.MAX_LINE + 1)]:
		assert_bool(_visitor.say(bad, 30)).is_false()
	assert_str(_visitor.line).is_equal("Lovely hedge weather.")


# --- the host checks a gesture ---------------------------------------------------------------


func test_a_baby_beside_the_neighbour_waves_and_the_neighbour_turns_fond() -> void:
	_walk_to_visitor(20)
	var answer := _gesture("wave")
	assert_bool(answer.ok()).override_failure_message(answer.reason).is_true()
	assert_str(answer.reason).is_not_empty()
	var view := _host.snapshot(BABY)["visitor"] as Dictionary
	assert_str(String(view["mood"])).is_equal("fond")
	assert_str(String(view["name"])).is_equal("Mr. Hedgewick")


func test_a_prank_turns_the_neighbour_annoyed() -> void:
	_walk_to_visitor(20)
	assert_bool(_gesture("prank").ok()).is_true()
	assert_str(String((_host.snapshot(BABY)["visitor"] as Dictionary)["mood"])).is_equal("annoyed")


func test_a_baby_far_from_the_neighbour_is_refused_and_nothing_changes() -> void:
	_now[0] = 20000
	_host.tick()
	var answer := _gesture("wave")
	assert_bool(answer.ok()).is_false()
	assert_int(answer.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	assert_str(String((_host.snapshot(BABY)["visitor"] as Dictionary)["mood"])).is_equal("calm")


func test_nobody_visiting_and_the_wrong_phase_refuse_a_gesture() -> void:
	_walk_to_visitor(20)
	_visitor.leave()
	assert_int(_gesture("wave").code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)
	assert_dict(_host.snapshot(BABY)["visitor"]).is_empty()
	assert_bool(_visitor.arrive(&"nbr_hedge", "Mr. Hedgewick", 0).is_empty()).is_true()
	_host.visitor = null
	assert_int(_gesture("prank").code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)
	_host.visitor = _visitor
	_host.engine.enter_phase(Phase.Id.SUNSET, 0, _now[0])
	assert_int(_gesture("wave").code).is_equal(HllHouseholdResult.Code.UNAVAILABLE)
	assert_dict(_host.snapshot(BABY)["visitor"]).is_empty()


func test_the_neighbour_has_left_by_the_end_of_the_day() -> void:
	_now[0] = 85000
	_host.tick()
	assert_dict(_host.snapshot(BABY)["visitor"]).is_empty()


func test_the_view_of_the_neighbour_is_small_plain_data() -> void:
	_walk_to_visitor(12)
	_visitor.say("x".repeat(HllVisitor.MAX_LINE), _host.engine.second)
	var view := _host.snapshot(BABY)["visitor"] as Dictionary
	var keys: Array = view.keys()
	keys.sort()
	assert_array(keys).is_equal(["id", "line", "mood", "name", "x", "y"])
	for key: String in ["id", "line", "mood", "name"]:
		assert_bool(view[key] is String).is_true()
	assert_bool(view["x"] is float and view["y"] is float).is_true()
	assert_int(String(view["line"]).length()).is_less_equal(HllHouseHost.TEXT_LIMIT)


# --- the plan of the house -----------------------------------------------------------------


func test_pressing_interact_on_the_neighbour_waves_or_with_a_flashlight_pranks() -> void:
	var waves := HllHouseActions.plan(&"neighbour", Phase.Id.DAY, {"held": []}, "E  Wave")
	assert_bool(waves["usable"]).is_true()
	assert_str(String(waves["steps"][0]["verb"])).is_equal("wave")
	var view := {"held": ["flashlight"]}
	var pranks := HllHouseActions.plan(&"neighbour", Phase.Id.DAY, view, "E  Wave")
	assert_str(String(pranks["steps"][0]["verb"])).is_equal("prank")
	assert_bool(HllHouseActions.plan(&"neighbour", Phase.Id.SUNSET, {}, "x")["usable"]).is_false()


# --- the scene -----------------------------------------------------------------------------


func _house() -> HllHousehold:
	var house: HllHousehold = auto_free(HOUSE_SCENE.instantiate())
	house.auto_start = false
	add_child(house)
	var local := HllLocalHouse.new(_host, BABY)
	house.link = local.link
	local.refresh()
	house.set_meta(&"local", local)
	return house


func test_the_scene_shows_the_neighbour_and_a_baby_beside_them_can_wave() -> void:
	var house := _house()
	house.start_day()
	_walk_to_visitor(20)
	(house.get_meta(&"local") as HllLocalHouse).refresh()
	house.baby.position = _host.position_of(BABY)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(house.neighbour.visible).is_true()
	assert_str(house.neighbour.title).is_equal("Mr. Hedgewick")
	var spot := house.position_of(&"neighbour")
	assert_vector(spot).is_equal(HllVisitor.position_at(_host.engine.second))
	assert_bool(house.interact_with(&"neighbour")).is_true()
	assert_str(String((_host.snapshot(BABY)["visitor"] as Dictionary)["mood"])).is_equal("fond")


func test_the_scene_has_no_neighbour_when_nobody_visits_or_at_night() -> void:
	var house := _house()
	house.start_day()
	_now[0] = 100000
	_host.tick()
	(house.get_meta(&"local") as HllLocalHouse).refresh()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(house.neighbour.visible).is_false()
	assert_bool(house.interact_with(&"neighbour")).is_false()
	_host.visitor = null
	house.start_bedtime()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(house.neighbour.visible).is_false()


func test_a_mood_and_a_line_are_saved_and_taken_back_for_the_same_neighbour_and_day() -> void:
	assert_str(_visitor.react(HllVisitor.GESTURE_PRANK, 0, 20)).is_empty()
	assert_bool(_visitor.say("Well, I never!", 20)).is_true()
	var saved := _visitor.to_dict()
	assert_str(HllSchema.validate(saved, HllVisitor.schema())).is_empty()
	var again := HllVisitor.new()
	assert_str(again.arrive(&"nbr_hedge", "Mr. Hedgewick", 0)).is_empty()
	assert_str(again.restore(saved)).is_empty()
	assert_str(String(again.view(0, 25)["mood"])).is_equal("annoyed")
	assert_str(String(again.view(0, 25)["line"])).is_equal("Well, I never!")
	assert_str(String(again.view(0, 40)["mood"])).is_equal("calm")


func test_a_saved_mood_for_another_neighbour_or_day_or_a_damaged_one_changes_nothing() -> void:
	_visitor.react(HllVisitor.GESTURE_WAVE, 0, 20)
	var saved := _visitor.to_dict()
	var other := HllVisitor.new()
	other.arrive(&"nbr_other", "Mrs. Other", 0)
	assert_str(other.restore(saved)).is_not_empty()
	var later := HllVisitor.new()
	later.arrive(&"nbr_hedge", "Mr. Hedgewick", 3)
	assert_str(later.restore(saved)).is_not_empty()
	var damaged := saved.duplicate()
	damaged["mood"] = "furious"
	var calm := HllVisitor.new()
	calm.arrive(&"nbr_hedge", "Mr. Hedgewick", 0)
	assert_str(calm.restore(damaged)).is_not_empty()
	assert_str(calm.restore("nonsense")).is_not_empty()
	assert_str(String(calm.mood)).is_equal("calm")
	assert_str(calm.line).is_empty()
