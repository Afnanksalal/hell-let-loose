extends GdUnitTestSuite
## Drives the real main scene through a whole solo day with no wipes or waits.

const MAIN := preload("res://game/scenes/main.tscn")
## The player's own files a night's stickers go to, so a real player's files are never touched.
const PROGRESS_FILE := "user://test_loop_progress.json"
const PLAYER_FILE := "user://test_loop_player.json"


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	game.personal_progress_path = PROGRESS_FILE
	game.player_file_path = PLAYER_FILE
	add_child(game)
	return game


func after_test() -> void:
	for path in [PROGRESS_FILE, PLAYER_FILE]:
		DirAccess.remove_absolute(path)


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


## Answers every storylet of the current phase with its first choice, or with its last one.
func _answer_stories(game: HllGame, last: bool = false) -> void:
	for i in 6:
		await get_tree().process_frame
		if game.current_story == null:
			return
		game.choose((game._offer["choices"] as Array).size() - 1 if last else 0)


func _in_phase(game: HllGame, phase: Phase.Id, seconds: float = 20.0) -> bool:
	return await _until(func() -> bool: return game.phase == phase, seconds)


## Moves the baby on screen and in the household. The household only believes a walk, so
## the test puts the baby there the way the host would.
func _put(game: HllGame, pos: Vector2) -> void:
	game.household.baby.position = pos
	game.home.host.place(game.home.actor, pos)


## `set_up` changes the campaign the way a story choice would; the household takes it in.
func _play_day_and_bedtime(game: HllGame, set_up: Callable, last: bool = false) -> void:
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game, last)
	set_up.call(game.campaign)
	game.home.adopt_story()
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	await _sneak_out(game)
	assert_bool(await _in_phase(game, Phase.Id.NIGHT)).is_true()


## Climbs out of the crib (one step a household second) and reaches the front door.
func _sneak_out(game: HllGame) -> void:
	(
		assert_bool(
			await _until(
				func() -> bool: return game.household.process_mode != Node.PROCESS_MODE_DISABLED
			)
		)
		. is_true()
	)
	for i in HllHouseholdTuning.load_default().climb_steps:
		game.home.advance(1.0)
		game.home.host.act(game.home.actor, {"id": "climb_%d" % i, "verb": "climb", "at": "crib"})
	(
		assert_bool(game.home.host.snapshot(game.home.actor)["stage"] >= HllEscape.Stage.FLOOR)
		. is_true()
	)
	_put(game, HllHouseLayout.FRONT_DOOR)


## Answers the dawn's stories, then walks back to the crib so the morning can end.
func _come_home(game: HllGame) -> void:
	await _answer_stories(game)
	assert_bool(await _until(_at_dawn.bind(game))).is_true()
	_put(game, game.household.position_of(&"crib"))
	assert_bool(game.household.interact_with(&"crib")).is_true()


func _at_dawn(game: HllGame) -> bool:
	return (
		game.household != null
		and game.household.mode == HllHousehold.Mode.DAWN
		and game.household.process_mode != Node.PROCESS_MODE_DISABLED
	)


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
	# A household cannot mend a vase, so this day must leave it standing: the day's story
	# is answered with its last (careful) choice.
	var dog_day := func(c: CampaignState) -> void:
		c.set_q(&"dog_friend", true)
		c.set_q(&"cookies_eaten", 2)
		c.set_q(&"suspicion", 0.0)
	await _play_day_and_bedtime(dog, dog_day, true)
	assert_bool(dog.campaign.has_flag(&"vase_broken")).is_false()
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
	await _come_home(game)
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
	# Nobody left the crib, so the dawn is over as soon as it starts.
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	assert_str(game.last_summary["night"]).is_equal("none")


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
	await _come_home(game)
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
	await _come_home(game)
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


func test_at_bedtime_the_baby_climbs_out_of_the_crib_on_its_own() -> void:
	var game := _game()
	game.start_solo(false, 8)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game)
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	var climbed := func() -> bool:
		return game.household != null and game.household.baby.input_enabled
	assert_bool(await _until(climbed, 10.0)).is_true()
	assert_int(int(game.home.host.snapshot(game.home.actor)["stage"])).is_greater_equal(
		HllEscape.Stage.FLOOR
	)


# --- growth: what the night pays, what is remembered, what is bought ------------------------


## Plays the first day, bedtime and a won night, and walks home: the morning card is up.
func _win_the_night(game: HllGame) -> void:
	await _reach_battle(game)
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	await _pick(game, "Ana", 2)
	await _pick(game, "Bo", 2)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	await _come_home(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()


func test_a_won_night_pays_is_remembered_and_is_saved() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _win_the_night(game)
	var progress := game.growth.progress
	assert_int(progress.balance(&"toy_parts")).is_equal(3)
	assert_int(progress.balance(&"nightmare_essence")).is_equal(1)
	assert_bool(progress.has_claimed("g1_d0_night_battle_a1")).is_true()
	# The player's own sticker went to the player's own file, once.
	assert_int(game.growth.personal.balance(&"stickers")).is_equal(1)
	assert_int(HllPersonalProgress.load_or_default(PROGRESS_FILE).balance(&"stickers")).is_equal(1)
	# The morning card says what the night paid.
	var facts: Array = game.last_summary["facts"]
	(
		assert_bool(facts.any(func(line: String) -> bool: return line.begins_with("Night haul")))
		. is_true()
	)
	# Remembered: the won fight, and the day's story choices.
	assert_dict(game.growth.book.records).contains_keys([&"foe_sock_monster"])
	(
		assert_bool(
			game.growth.book.records.keys().any(
				func(id: StringName) -> bool: return String(id).begins_with("story_")
			)
		)
		. is_true()
	)
	assert_bool(game.growth.legacy.stages.has(&"ana")).is_true()
	# All of it is in the save.
	var saved := HllSave.load_game()
	assert_int((saved["progression"] as HllCampaignProgress).balance(&"toy_parts")).is_equal(3)
	assert_dict((saved["chronicle"] as HllMemoryBook).records).contains_keys([&"foe_sock_monster"])
	assert_bool((saved["legacy"] as HllLegacy).stages.has(&"ana")).is_true()
	HllSave.delete()


func test_the_night_is_not_paid_twice_when_the_game_is_reloaded() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _win_the_night(game)
	game.start_solo(true)
	assert_int(game.campaign.day_index).is_equal(1)
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(3)
	# Day 0's night, reported again after the reload (a replayed message), pays nothing.
	var actors: Array[StringName] = [&"ana"]
	var again := game.growth.host.report_outcome(&"night_battle", &"won", 0, 1, actors)
	assert_int(again.status).is_equal(HllProgressResult.Status.DUPLICATE)
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(3)
	HllSave.delete()


func test_the_morning_shop_buys_an_upgrade_the_household_then_uses() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _win_the_night(game)
	game.growth.progress.balances[&"toy_parts"] = 10
	game.results.workshop_button.pressed.emit()
	var shop := game.desk.workshop
	assert_object(shop).is_not_null()
	assert_object(shop.get_viewport().gui_get_focus_owner()).is_not_null()
	shop.row_button(&"wagon_hitch").pressed.emit()
	assert_bool(game.growth.progress.owns_upgrade(&"wagon_hitch")).is_true()
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(6)
	assert_str(shop.message()).is_equal(HllContent.ui_text("workshop.bought"))
	# The household reads the same equipment: a baby may now carry three things.
	assert_int(game.home.host.engine.hold_limit()).is_equal(3)
	# Bought after the morning's save, so it was saved again.
	var saved := HllSave.load_game()
	(
		assert_bool((saved["progression"] as HllCampaignProgress).owns_upgrade(&"wagon_hitch"))
		. is_true()
	)
	shop.done_button().pressed.emit()
	assert_object(game.desk.workshop).is_null()
	assert_bool(game.results.workshop_button.has_focus()).is_true()
	game.results.next_button.pressed.emit()
	assert_bool(await _in_phase(game, Phase.Id.DAY)).is_true()
	assert_int(game.home.host.engine.hold_limit()).is_equal(3)
	game.start_solo(true)
	assert_bool(game.growth.progress.owns_upgrade(&"wagon_hitch")).is_true()
	assert_int(game.home.host.engine.hold_limit()).is_equal(3)
	HllSave.delete()


func test_the_shop_refuses_what_the_night_has_not_paid_for() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	await _win_the_night(game)
	game.results.workshop_button.pressed.emit()
	var shop := game.desk.workshop
	shop.row_button(&"rattle_shockwave").pressed.emit()
	assert_bool(game.growth.progress.owns_upgrade(&"rattle_shockwave")).is_false()
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(3)
	assert_str(shop.message()).is_not_empty()
	# Asking the host anyway (a hacked client) is refused too, and nothing changes.
	game.desk.buy_upgrade(&"rattle_shockwave")
	assert_bool(game.growth.progress.owns_upgrade(&"rattle_shockwave")).is_false()
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(3)
	HllSave.delete()


func test_a_character_grows_up_at_dawn_and_the_morning_says_so() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	# The eleventh day of a campaign whose baby has been a baby since day 0: the firsts of this
	# day and night (a fight, a win, a story choice) are what it still needs (D229).
	game.campaign.day_index = 10
	await _reach_battle(game)
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	await _pick(game, "Ana", 2)
	await _pick(game, "Bo", 2)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	assert_int(game.growth.legacy.stage_of(&"ana")).is_equal(0)  # not before dawn ends
	await _come_home(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	assert_int(game.growth.legacy.stage_of(&"ana")).is_equal(1)
	var facts: Array = game.last_summary["facts"]
	assert_bool(facts.any(func(line: String) -> bool: return line.contains("grew up"))).is_true()
	assert_int(int((HllSave.load_game()["legacy"] as HllLegacy).stage_of(&"ana"))).is_equal(1)
	HllSave.delete()


func test_the_battle_asks_the_campaign_for_the_shockwave() -> void:
	var game := _game()
	game.start_solo(false, 3)
	game.growth.progress.balances[&"toy_parts"] = 20
	game.growth.progress.balances[&"nightmare_essence"] = 20
	assert_bool(game.growth.progress.buy_upgrade(&"rattle_shockwave").ok()).is_true()
	await _reach_battle(game)
	assert_bool(game.battle.engine.has_function(&"shockwave")).is_true()
	HllSave.delete()


func test_the_generation_does_not_end_before_the_final_adult_stage_is_over() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	var early := game.finish_generation()
	assert_int(early.status).is_equal(HllEndingHandoff.Status.TRANSITION_REFUSED)
	assert_int(early.transition_status).is_equal(HllGenerationTransition.Status.NOT_READY)
	assert_bool(game.campaign.has_flag(&"finale_complete")).is_false()
	assert_bool(game.world_front.reputation.final.is_empty()).is_true()
	assert_bool(HllSave.exists()).is_false()
	(
		assert_bool(
			game.world_front.finale_ready(
				game.campaign,
				game.growth.legacy,
				game.growth.life.catalogue.final_index(),
				[&"ana"] as Array[StringName]
			)
		)
		. is_false()
	)
	HllSave.delete()


## A played ending in solo: the adult stage runs out at the end of a real night and dawn, the
## ending is earned from what the baby did, told on the epilogue card, and the next
## generation starts from the save the handoff wrote.
func test_a_played_ending_starts_the_next_generation_in_solo() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	# Ana has been an adult for the whole final stage.
	game.growth.legacy.stages[&"ana"] = {"stage": 4, "since_day": 0}
	game.campaign.day_index = HllWorldFront.ADULT_DAYS
	game.growth.progress.balances[&"toy_parts"] = 5
	await _reach_battle(game)
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	await _pick(game, "Ana", 2)
	await _pick(game, "Bo", 2)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	await _come_home(game)
	assert_bool(await _until(func() -> bool: return game.epilogue != null)).is_true()
	assert_object(game.results).is_null()
	assert_str(game.epilogue.title_label.text).is_not_empty()
	assert_str(game.epilogue.lines_label.text).is_not_empty()
	var ending := StringName(game.world_front.reputation.final["ending"])
	assert_bool(game.world_front.catalogue.endings.has(ending)).is_true()
	assert_bool(HllInheritance.load_default().has_ending(ending)).is_true()
	var archive := HllGenerationTransition.archive_path(HllSave.PATH, 1)
	assert_bool(HllSaveStore.exists(archive)).is_true()
	var heard := game.variety.novelty.total()
	assert_int(heard).is_greater(0)
	game.epilogue.continue_button.pressed.emit()
	assert_bool(await _in_phase(game, Phase.Id.DAY)).is_true()
	assert_int(game.growth.legacy.generation).is_equal(2)
	assert_str(String(game.growth.legacy.ending)).is_equal(String(ending))
	assert_int(game.growth.legacy.stage_of(&"ana")).is_equal(0)
	assert_int(game.growth.progress.balance(&"toy_parts")).is_equal(0)
	assert_bool(game.campaign.has_flag(&"finale_complete")).is_false()
	# The world remembers and the reputation starts again.
	assert_int(game.world_front.world.memory.generation).is_equal(2)
	assert_bool(game.world_front.reputation.final.is_empty()).is_true()
	assert_int(game.variety.novelty.total()).is_greater_equal(heard)
	HllSave.delete()
	HllSave.delete(archive)


func test_a_client_cannot_end_a_generation() -> void:
	var game := _game()
	game.coop = true
	var refused := game.finish_generation()
	assert_bool(refused.ok()).is_false()
	assert_str(refused.message).is_not_empty()


## The day generator's plan drives the live day: the banner, the parent's watchfulness, the
## story and the journal.
func test_the_day_plan_drives_the_live_day() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 5)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	var plan := game.world_front.plan
	assert_dict(plan).is_not_empty()
	assert_int(int(plan["day"])).is_equal(0)
	var log: Array[Dictionary] = game.home.host.engine.suspicion.log
	assert_bool(log.any(func(e: Dictionary) -> bool: return e["cause"] == &"day_plan")).is_true()
	assert_int(int(game.campaign.get_q(&"plan_weather", 0))).is_equal(1)
	(
		assert_bool(
			game.campaign.journal.any(func(e: Dictionary) -> bool: return e["kind"] == &"world_day")
		)
		. is_true()
	)
	HllSave.delete()
