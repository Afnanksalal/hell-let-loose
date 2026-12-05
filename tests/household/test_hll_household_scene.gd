extends GdUnitTestSuite
## The house scene runs on its own and honours start_day / start_bedtime.

const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")


func test_house_scene_starts_day_and_bedtime() -> void:
	var scene: PackedScene = HOUSE_SCENE
	var house: HllHousehold = auto_free(scene.instantiate())
	add_child(house)
	await get_tree().process_frame
	assert_int(house.mode).is_equal(HllHousehold.Mode.DAY)
	assert_float(house.time_left).is_equal_approx(HllHousehold.DAY_SECONDS, 1.0)
	var state := CampaignState.new()
	house.start_bedtime(state)
	await get_tree().physics_frame
	assert_int(house.mode).is_equal(HllHousehold.Mode.BEDTIME)
	assert_float(state.get_q(&"suspicion")).is_equal(0.0)


func test_bedtime_reaching_the_door_escapes() -> void:
	var scene: PackedScene = HOUSE_SCENE
	var house: HllHousehold = auto_free(scene.instantiate())
	house.auto_start = false
	add_child(house)
	var result: Array[bool] = []
	house.escaped.connect(func(ok: bool) -> void: result.append(ok))
	house.start_bedtime(CampaignState.new())
	house.baby.position = Vector2(2850, 330)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_array(result).is_equal([true])


func test_day_timer_ends_the_day() -> void:
	var scene: PackedScene = HOUSE_SCENE
	var house: HllHousehold = auto_free(scene.instantiate())
	house.auto_start = false
	add_child(house)
	var finished: Array[bool] = []
	house.day_finished.connect(func() -> void: finished.append(true))
	house.start_day(CampaignState.new())
	house.time_left = 0.01
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_array(finished).has_size(1)
