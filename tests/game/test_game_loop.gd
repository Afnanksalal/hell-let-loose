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


## Waits for `who`'s move menu in the battle, then picks card `index`.
func _pick(game: HllGame, who: String, index: int) -> void:
	var menu: HllMoveMenu = game.battle.get_node("Menu")
	assert_bool(await _until(func() -> bool: return menu.is_open and menu.title == who)).is_true()
	var entry: Dictionary = menu.entries[index]
	menu.close()
	menu.picked.emit(entry)


## Plays a day and a bedtime and answers the night's opening story, so the night's
## battle is on screen.
func _reach_battle(game: HllGame) -> void:
	await _play_day_and_bedtime(game, func(c: CampaignState) -> void: c.set_q(&"cookies_eaten", 1))
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.battle != null)).is_true()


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
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	await _pick(game, "Ana", 2)
	await _pick(game, "Bo", 2)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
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


func test_a_lost_night_is_written_and_the_game_goes_on() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 4)
	await _reach_battle(game)
	var engine := game.battle.engine
	for id in engine.party_ids():
		engine.fighter(id).hp = 0
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	assert_bool(game.campaign.has_flag(&"night_lost")).is_true()
	assert_bool(game.campaign.has_flag(&"night_won")).is_false()
	assert_str(String(engine.outcome)).is_equal("lost")
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	assert_str(game.last_summary["night"]).is_equal("lost")
	assert_int(game.campaign.day_index).is_equal(1)
	HllSave.delete()


func test_a_downed_baby_is_woken_with_a_bottle_and_the_item_is_saved() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _reach_battle(game)
	var engine := game.battle.engine
	var bottle := HllBattleItems.bottle_of(game.items, &"ana")
	assert_str(String(bottle)).is_not_empty()
	var bo := engine.fighter(&"bo")
	bo.hp = 0
	bo.downed = true
	engine.fighter(engine.enemy_id).hp = 0
	var menu: HllMoveMenu = game.battle.get_node("Menu")
	assert_bool(await _until(func() -> bool: return menu.is_open and menu.title == "Ana")).is_true()
	assert_int(menu.entries.size()).is_equal(5)
	assert_bool(menu.entries[4].has("item")).is_true()
	assert_str(String(menu.entries[4]["target"])).is_equal("bo")
	assert_bool(game.battle.state["actors"][&"bo"]["downed"]).is_true()
	await _pick(game, "Ana", 4)
	assert_bool(await _until(func() -> bool: return not bo.downed)).is_true()
	assert_int(bo.hp).is_equal(32)
	assert_bool(game.items.is_gone(bottle)).is_true()
	# The bottle is a free action: Ana still moves, and Bo, now standing, moves too.
	await _pick(game, "Ana", 2)
	await _pick(game, "Bo", 2)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	assert_bool(game.campaign.has_flag(&"night_won")).is_true()
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	var saved := HllSave.load_game()
	assert_str(saved["items"]["items"][String(bottle)]["place"]).is_equal("gone")
	HllSave.delete()


func test_without_a_bottle_a_downed_baby_stays_down_and_no_card_is_offered() -> void:
	var game := _game()
	game.start_solo(false, 6)
	await _reach_battle(game)
	var engine := game.battle.engine
	var spare := HllBattleItems.bottle_of(game.items, &"ana")
	assert_bool(game.items.put_down(&"ana", spare, HllBattleItems.SPOT, &"drop").ok()).is_true()
	var bo := engine.fighter(&"bo")
	bo.hp = 0
	bo.downed = true
	var menu: HllMoveMenu = game.battle.get_node("Menu")
	assert_bool(await _until(func() -> bool: return menu.is_open and menu.title == "Ana")).is_true()
	assert_int(menu.entries.size()).is_equal(4)
	assert_bool(bo.downed).is_true()
