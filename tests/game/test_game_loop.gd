extends GdUnitTestSuite
## Drives the real main scene through a whole solo day with no wipes or waits.

const MAIN := preload("res://game/scenes/main.tscn")


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	add_child(game)
	return game


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


## Answers every storylet of the current phase with its first choice.
func _answer_stories(game: HllGame) -> void:
	for i in 6:
		await get_tree().process_frame
		if game.current_story == null:
			return
		game.choose(0)


func _in_phase(game: HllGame, phase: Phase.Id, seconds: float = 20.0) -> bool:
	return await _until(func() -> bool: return game.phase == phase, seconds)


func _play_day_and_bedtime(game: HllGame, set_up: Callable) -> void:
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game)
	set_up.call(game.campaign)
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	await get_tree().physics_frame
	game.household.baby.position = Vector2(2850, 330)
	assert_bool(await _in_phase(game, Phase.Id.NIGHT)).is_true()


func _night_story_id(game: HllGame) -> StringName:
	assert_bool(await _until(func() -> bool: return game.current_story != null)).is_true()
	return game.current_story.id


func test_vase_day_and_dog_day_give_different_nights() -> void:
	var vase := _game()
	vase.start_solo(false, 11)
	await _play_day_and_bedtime(
		vase,
		func(c: CampaignState) -> void:
			c.set_q(&"vase_broken", true)
			c.set_q(&"suspicion", 55.0)
	)
	var vase_night := await _night_story_id(vase)
	vase.free()
	await get_tree().process_frame
	var dog := _game()
	dog.start_solo(false, 11)
	await _play_day_and_bedtime(
		dog,
		func(c: CampaignState) -> void:
			c.set_q(&"dog_friend", true)
			c.set_q(&"vase_broken", false)
			c.set_q(&"cookies_eaten", 2)
			c.set_q(&"suspicion", 0.0)
	)
	var dog_night := await _night_story_id(dog)
	assert_str(str(vase_night)).is_not_equal(str(dog_night))


func test_full_solo_loop_reaches_day_two_and_saves() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _play_day_and_bedtime(game, func(c: CampaignState) -> void: c.set_q(&"cookies_eaten", 1))
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.battle != null)).is_true()
	var menu: HllMoveMenu = game.battle.get_node("Menu")
	assert_bool(await _until(func() -> bool: return menu.is_open)).is_true()
	game.battle.state["actors"][game.battle.enemy.id]["hp"] = 0
	menu.close()
	menu.chosen.emit(menu.entries[2]["move"])
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 60.0)).is_true()
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	assert_str(game.last_summary["night"]).is_equal("won")
	assert_int(game.campaign.day_index).is_equal(1)
	assert_bool(HllSave.exists()).is_true()
	game.results.next_button.pressed.emit()
	assert_bool(await _in_phase(game, Phase.Id.DAY)).is_true()
	assert_float(game.memory.strength_of(&"binky_blast")).is_greater(
		game.memory.strength_of(&"diaper_bomb")
	)
	HllSave.delete()


func test_getting_caught_at_bedtime_skips_the_night() -> void:
	var game := _game()
	game.start_solo(false, 5)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game)
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	await get_tree().physics_frame
	game.household.escaped.emit(false)
	assert_bool(await _in_phase(game, Phase.Id.MORNING)).is_true()
	assert_bool(game.campaign.has_flag(&"bedtime_caught")).is_true()
