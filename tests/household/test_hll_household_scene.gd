extends GdUnitTestSuite
## The house scene runs on its own (with a household of its own) and follows its link.

const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")


func _house(auto: bool = false) -> HllHousehold:
	var house: HllHousehold = auto_free(HOUSE_SCENE.instantiate())
	house.auto_start = auto
	add_child(house)
	return house


## A scene joined to a household on a clock the test moves.
func _joined(house: HllHousehold, now: Array[int]) -> HllLocalHouse:
	var host := HllHouseHost.new(func() -> int: return now[0])
	assert_str(host.setup(3, [&"ana"])).is_empty()
	var local := HllLocalHouse.new(host, &"ana")
	house.link = local.link
	local.refresh()
	return local


func test_house_scene_starts_day_on_its_own_and_bedtime_on_request() -> void:
	var house := _house(true)
	await get_tree().process_frame
	assert_int(house.mode).is_equal(HllHousehold.Mode.DAY)
	assert_float(house.time_left).is_equal_approx(HllHousehold.DAY_SECONDS, 1.0)
	assert_object(house.link).is_not_null()
	house.start_bedtime()
	await get_tree().physics_frame
	assert_int(house.mode).is_equal(HllHousehold.Mode.BEDTIME)
	assert_bool(house.baby.input_enabled).is_false()  # climbing out of the crib first


func test_bedtime_reaching_the_door_escapes() -> void:
	var house := _house()
	var now: Array[int] = [0]
	var local := _joined(house, now)
	var result: Array[bool] = []
	house.escaped.connect(func(ok: bool) -> void: result.append(ok))
	house.start_bedtime()
	house.baby.position = Vector2(2850, 330)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_array(result).is_equal([true])
	assert_object(local).is_not_null()


func test_day_timer_ends_the_day() -> void:
	var house := _house()
	var local := _joined(house, [0])
	var finished: Array[bool] = []
	house.day_finished.connect(func() -> void: finished.append(true))
	house.start_day()
	house.time_left = 0.01
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_array(finished).has_size(1)
	assert_object(local).is_not_null()


func test_interacting_asks_the_household_and_shows_its_answer() -> void:
	var house := _house()
	var now: Array[int] = [0]
	var local := _joined(house, now)
	house.start_day()
	house.baby.position = house.position_of(&"flashlight")
	local.host.place(&"ana", house.baby.position)
	assert_bool(house.interact_with(&"flashlight")).is_true()
	assert_bool(house.link.holds(&"flashlight")).is_true()
	# Holding it, the flashlight only gets a line, and nothing far away can be used.
	house.baby.position = Vector2(2850, 330)
	assert_bool(house.interact_with(&"flashlight")).is_false()


func test_the_dawn_ends_when_the_household_says_how_it_went() -> void:
	var house := _house()
	var now: Array[int] = [0]
	var local := _joined(house, now)
	local.host.enter_phase(Phase.Id.SUNSET, 0)
	local.host.enter_phase(Phase.Id.DAWN, 0)
	local.refresh()
	var results: Array[String] = []
	house.dawn_finished.connect(func(r: String) -> void: results.append(r))
	house.start_dawn()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_array(results).is_equal(["stayed_in"])
