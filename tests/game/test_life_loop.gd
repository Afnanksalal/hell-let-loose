extends GdUnitTestSuite
## The life systems in the real main scene, solo, with no wipes or waits (D220 to D229): a
## baby grows past the baby stage from what the day held, a mentor helps in the night's
## fight, the crafting table in the house makes an item, the sticker stand sells a cosmetic,
## and the generation change carries only cosmetics.

const MAIN := preload("res://game/scenes/main.tscn")
const PROGRESS_FILE := "user://test_life_loop_progress.json"
const PLAYER_FILE := "user://test_life_loop_player.json"
const MENTOR: StringName = &"gran"


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	game.personal_progress_path = PROGRESS_FILE
	game.player_file_path = PLAYER_FILE
	add_child(game)
	return game


func before_test() -> void:
	HllSave.delete()


func after_test() -> void:
	HllSave.delete()
	for path in [PROGRESS_FILE, PLAYER_FILE]:
		DirAccess.remove_absolute(path)
	for generation in [1, 2]:
		DirAccess.remove_absolute(HllGenerationTransition.archive_path(HllSave.PATH, generation))


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func _answer_stories(game: HllGame, last: bool = false) -> void:
	for i in 6:
		await get_tree().process_frame
		if game.current_story == null:
			return
		game.choose((game._offer["choices"] as Array).size() - 1 if last else 0)


func _in_phase(game: HllGame, phase: Phase.Id, seconds: float = 20.0) -> bool:
	return await _until(func() -> bool: return game.phase == phase, seconds)


func _put(game: HllGame, pos: Vector2) -> void:
	game.household.baby.position = pos
	game.home.host.place(game.home.actor, pos)


## A later generation's start: a baby for ten days already, a mentor of an earlier generation,
## the ingredients of a cosmetic recipe and some stickers.
func _set_up(game: HllGame) -> HllRecipe:
	game.growth.legacy.stages[&"ana"] = {"stage": 0, "since_day": -10}
	var life := game.growth.life
	(
		assert_bool(
			(
				life
				. social
				. mentors
				. adopt(MENTOR, 1, 80, 0, game.campaign.rng_seed, &"sneaky_aunt")
				. ok()
			)
		)
		. is_true()
	)
	var recipe := HllLifeFront.starter_recipe(&"cosmetic")
	for input: String in recipe.inputs:
		life.gear.add_ingredient(StringName(input), 1)
	game.growth.personal.balances[&"stickers"] = 10
	return recipe


## Opens the crafting table in the house and makes `recipe` through the panel.
func _craft(game: HllGame, recipe: HllRecipe) -> void:
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game, true)
	_put(game, game.household.position_of(&"craft_table"))
	assert_bool(game.household.interact_with(&"craft_table")).is_true()
	var table := game.life_desk.table
	assert_object(table).is_not_null()
	for input: String in recipe.inputs:
		table.row_button("i:%s" % input).pressed.emit()
	var verb := String(HllItemCatalog.shared().tables.verb(recipe.verb)["name"])
	for i in 10:
		if table.status().begins_with("Verb: %s." % verb):
			break
		table.action_button("verb").pressed.emit()
	table.action_button("make").pressed.emit()
	assert_str(table.message()).contains("You made")
	table.closed.emit()
	assert_object(game.life_desk.table).is_null()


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
	_put(game, HllHouseLayout.FRONT_DOOR)


func _menu(game: HllGame) -> HllMoveMenu:
	return game.battle.get_node("Menu")


func _pick(game: HllGame, who: String, which: Callable) -> void:
	var menu := _menu(game)
	assert_bool(await _until(func() -> bool: return menu.is_open and menu.title == who)).is_true()
	for entry: Dictionary in menu.entries:
		if which.call(entry):
			menu.close()
			menu.picked.emit(entry)
			return
	fail("no card on %s's menu fits" % who)


func _at_dawn(game: HllGame) -> bool:
	return (
		game.household != null
		and game.household.mode == HllHousehold.Mode.DAWN
		and game.household.process_mode != Node.PROCESS_MODE_DISABLED
	)


func _mentor_helped(game: HllGame) -> bool:
	for event: Dictionary in game.battle.engine.event_log:
		if event["type"] == &"mentor_help":
			return true
	return false


func _come_home(game: HllGame) -> void:
	await _answer_stories(game)
	assert_bool(await _until(_at_dawn.bind(game))).is_true()
	_put(game, game.household.position_of(&"crib"))
	assert_bool(game.household.interact_with(&"crib")).is_true()


func test_a_whole_life_day_grows_crafts_calls_a_mentor_shops_and_hands_over() -> void:
	var game := _game()
	game.start_solo(false, 5)
	var recipe := _set_up(game)
	# By day: the crafting table makes the cosmetic, and that is a first.
	await _craft(game, recipe)
	var made := game.growth.life.gear.items_of_kind(&"cosmetic")
	assert_int(made.size()).is_equal(1)
	assert_str(made[0].origin).is_equal("craft:%s" % recipe.id)
	assert_bool(game.campaign.has_flag(&"milestone_first_craft")).is_true()
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	await _sneak_out(game)
	assert_bool(await _in_phase(game, Phase.Id.NIGHT)).is_true()
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.battle != null)).is_true()
	# At night: the mentor's card is a free action and the engine takes the help.
	await _pick(game, "Ana", func(entry: Dictionary) -> bool: return entry.has("mentor"))
	assert_bool(await _until(_mentor_helped.bind(game))).is_true()
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	await _pick(game, "Ana", func(entry: Dictionary) -> bool: return entry.has("move"))
	await _pick(game, "Bo", func(entry: Dictionary) -> bool: return entry.has("move"))
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	await _come_home(game)
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()
	# The morning: the baby is a toddler now, from the firsts of the day.
	assert_int(game.growth.legacy.stage_of(&"ana")).is_equal(1)
	var facts: Array = game.last_summary["facts"]
	assert_bool(facts.any(func(line: String) -> bool: return line.contains("toddler"))).is_true()
	# The sticker stand sells one of today's cosmetics for the player's own stickers.
	game.life_desk.open_stand(game.results)
	var offers := game.life_desk.stand_offers()
	assert_array(offers).is_not_empty()
	var price := HllStickerOffers.price_of(offers[0])
	var before := game.growth.personal.balance(&"stickers")
	game.life_desk.stand.row_button(String(offers[0])).pressed.emit()
	assert_bool(game.growth.personal.owns_cosmetic(offers[0])).is_true()
	assert_int(game.growth.personal.balance(&"stickers")).is_equal(before - price)
	assert_bool(HllPlayerData.load_or_default(PLAYER_FILE).is_unlocked(offers[0])).is_true()
	game.life_desk.stand.closed.emit()
	# The generation change carries only cosmetics, as heirlooms of generation 1.
	game.campaign.set_q(&"finale_complete", true)
	game.growth.legacy.stages[&"ana"] = {"stage": 4, "since_day": 0}
	var done := game.finish_generation(&"cycle")
	assert_bool(done.ok()).is_true()
	var next: Dictionary = done.payload
	assert_int(int(next["legacy"]["generation"])).is_equal(2)
	var carried: Array = next["gear"]["items"]
	assert_array(carried).is_not_empty()
	for entry: Dictionary in carried:
		assert_str(String(entry["kind"])).is_equal("cosmetic")
		assert_int(int(entry["heirloom"])).is_equal(1)
	assert_dict(next["gear"]["ingredients"]).is_empty()
	assert_bool((next["social"]["mentors"]["mentors"] as Dictionary).has("ana")).is_true()
	assert_int(int(next["social"]["tokens"]["balance"])).is_equal(0)
	assert_int(int(next["campaign"]["day_index"])).is_equal(0)
