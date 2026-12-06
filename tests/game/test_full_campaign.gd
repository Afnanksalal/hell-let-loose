extends GdUnitTestSuite
## Whole campaigns played headless by HllCampaignDriver: from the first day through baby,
## toddler, kid, teen and adult purely by the stage rules, to an ending the play earned, and on
## into generation two, which keeps only cosmetics. The narrator never says a line twice. It
## also measures the days each stage takes, so a change to the pacing shows up as a failure of
## the feel the owner asked for. See docs/progression/stage-pacing.md.

const SEEDS: Array[int] = [11, 23, 37]
const SKILL: float = 0.9
## The campaign must end by itself well before this many days.
const DAY_LIMIT: int = 220
## All three campaigns together must play within this time.
const TIME_LIMIT_MSEC: int = 300000
## The feel: the whole campaign is 60 to 150 played days, and the teen stage is the longest.
const WHOLE_MIN_DAYS: int = 60
const WHOLE_MAX_DAYS: int = 150
const STAGES: Array[String] = ["baby", "toddler", "kid", "teen", "adult"]
## The smoke through the real game: days the driver plays before the game takes over.
const SMOKE_DAYS: int = 3
const MAIN := preload("res://game/scenes/main.tscn")
## Sections the day's first story offer writes: the pending offer, its qualities and its novelty.
const DAY_OPENING: Array[String] = ["campaign", "story", "variety"]
const GAME_PROGRESS: String = "user://test_full_game_progress.json"
const GAME_PLAYER: String = "user://test_full_game_player.json"

var _drivers: Array[HllCampaignDriver] = []


func before_test() -> void:
	HllSave.delete()


func after_test() -> void:
	for driver in _drivers:
		driver.clean_up()
	_drivers.clear()
	HllSave.delete()
	for path in [GAME_PROGRESS, GAME_PLAYER]:
		DirAccess.remove_absolute(path)


func _driver(seed_value: int, name: String) -> HllCampaignDriver:
	var driver := HllCampaignDriver.new(seed_value, SKILL, name)
	driver.clean_up()
	_drivers.append(driver)
	return driver


## Plays one campaign to its ending, or to the day limit or the deadline.
func _play(driver: HllCampaignDriver, deadline: int) -> void:
	driver.start_new()
	while not driver.generation_over and driver.days.size() < DAY_LIMIT:
		if Time.get_ticks_msec() >= deadline:
			break
		driver.play_day()


## The days each stage lasted, by stage id: the first day of the next stage (or the ending's
## day for the last) minus the first day of the stage. Day 0 is the first day.
func _lengths(driver: HllCampaignDriver) -> Dictionary:
	var reached := driver.stage_days()
	var out: Dictionary = {}
	var start := 0
	for i in STAGES.size():
		var stop: int = (
			int(reached[STAGES[i + 1]]) if i + 1 < STAGES.size() else int(driver.ending["day"])
		)
		out[STAGES[i]] = stop - start
		start = stop
	return out


func test_three_seeds_grow_from_baby_to_an_earned_ending_and_a_second_generation() -> void:
	var deadline := Time.get_ticks_msec() + TIME_LIMIT_MSEC
	for seed_value in SEEDS:
		var driver := _driver(seed_value, "full")
		_play(driver, deadline)
		assert_array(driver.problems).is_empty()
		(
			assert_bool(driver.generation_over)
			. override_failure_message(
				"seed %d did not reach its ending in %d days" % [seed_value, driver.days.size()]
			)
			. is_true()
		)
		_check_growth(driver, seed_value)
		_check_the_next_generation(driver, seed_value)


## The stages came one after the other, each through the stage rules and the one aging path, and
## the ending is one the play earned.
func _check_growth(driver: HllCampaignDriver, seed_value: int) -> void:
	var reached := driver.stage_days()
	var previous := 0
	for stage in STAGES.slice(1):
		(
			assert_bool(reached.has(stage))
			. override_failure_message("seed %d never became a %s" % [seed_value, stage])
			. is_true()
		)
		assert_int(int(reached[stage])).is_greater(previous)
		previous = int(reached[stage])
	var aged := driver.campaign.journal.filter(
		func(entry: Dictionary) -> bool: return entry.get("kind") == &"age"
	)
	assert_int(aged.size()).is_equal(STAGES.size() - 1)
	for i in aged.size():
		assert_int(int((aged[i]["data"] as Dictionary)["to"])).is_equal(i + 1)
	# The adult stage ran its course before the ending was told.
	assert_int(int(driver.ending["day"]) - previous).is_greater_equal(HllWorldFront.ADULT_DAYS)
	var ending := StringName(driver.ending["id"])
	assert_bool(driver.world_front.catalogue.endings.has(ending)).is_true()
	assert_bool(driver.arcs_done_count() >= 3).is_true()
	var lengths := _lengths(driver)
	var total := driver.days.size()
	print("FULL seed=%d total=%d stages=%s ending=%s" % [seed_value, total, lengths, ending])
	assert_int(total).is_between(WHOLE_MIN_DAYS, WHOLE_MAX_DAYS)
	for stage in ["baby", "toddler", "kid", "adult"]:
		assert_int(int(lengths["teen"])).is_greater(int(lengths[stage]))
	_check_the_narrator(driver, seed_value)


## No narrator line is heard twice in a campaign.
func _check_the_narrator(driver: HllCampaignDriver, seed_value: int) -> void:
	var heard: Dictionary = {}
	for echo in driver.lines:
		for line in echo.split("\n", false):
			(
				assert_bool(heard.has(line))
				. override_failure_message(
					"seed %d: the narrator said '%s' twice" % [seed_value, line]
				)
				. is_false()
			)
			heard[line] = true
	assert_int(heard.size()).is_greater(50)


## The handoff's save starts generation two: the world and the heirlooms carry, nothing else.
func _check_the_next_generation(driver: HllCampaignDriver, seed_value: int) -> void:
	var next := HllCampaignDriver.new(seed_value, SKILL, "full")
	_drivers.append(next)
	assert_str(next.resume()).is_empty()
	assert_int(next.growth.legacy.generation).is_equal(2)
	assert_str(String(next.growth.legacy.ending)).is_equal(String(driver.ending["id"]))
	assert_int(next.growth.legacy.stage_of(next.actor)).is_equal(0)
	assert_bool(next.campaign.has_flag(HllWorldFront.FINALE_FLAG)).is_false()
	assert_bool(next.world_front.reputation.final.is_empty()).is_true()
	for id: StringName in next.growth.progress.balances:
		assert_int(next.growth.progress.balance(id)).is_equal(0)
	# Only cosmetics carry (D259): the upgrades are reset.
	assert_array(next.growth.progress.upgrades).is_empty()
	# No memory is carried: a new baby starts with none.
	assert_dict(next.memory.entries).is_empty()
	assert_dict(next.habits.entries).is_empty()
	var gear := next.growth.life.gear
	assert_dict(gear.ingredients).is_empty()
	for item in gear.items:
		assert_str(String(item.kind)).is_equal("cosmetic")
		assert_int(item.heirloom).is_greater(0)
	assert_float(next.growth.life.stage_book.earned.memories).is_equal(0.0)
	# The new generation plays on from the handoff's own household, with no notice (D260).
	for i in 3:
		next.play_day()
	assert_array(next.problems).is_empty()
	assert_str(String(next.days[0]["stage"])).is_equal("baby")


# --- the smoke through the real game loop ------------------------------------------------------


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	game.personal_progress_path = GAME_PROGRESS
	game.player_file_path = GAME_PLAYER
	add_child(game)
	return game


## Each saved section of the game's payload and of the driver's has the same fingerprint, except\n## the ones the game's first story of the day changes as soon as it starts the day (the driver\n## offers it later, as it plays), whose journals still agree.
func _assert_same_saves(game_payload: Dictionary, driver: HllCampaignDriver, what: String) -> void:
	var from_game := driver.section_digests(game_payload)
	var from_driver := driver.section_digests()
	assert_array(from_game.keys()).is_equal(from_driver.keys())
	var game_journal: Array = HllSaveCodec.plain_data(
		(game_payload["campaign"] as Dictionary)["journal"]
	)
	var driver_journal: Array = HllSaveCodec.plain_data(driver.campaign.journal)
	assert_int(game_journal.size()).is_between(driver_journal.size(), driver_journal.size() + 2)
	for i in driver_journal.size():
		assert_bool(game_journal[i] == driver_journal[i]).is_true()
	for key: Variant in from_driver:
		if DAY_OPENING.has(key):
			continue
		(
			assert_str(String(from_game[key]))
			. override_failure_message("%s: the saved section '%s' differs" % [what, key])
			. is_equal(String(from_driver[key]))
		)


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func _answer_stories(game: HllGame) -> void:
	for i in 6:
		await get_tree().process_frame
		if game.current_story == null:
			return
		game.choose(0)


func _in_phase(game: HllGame, phase: Phase.Id, seconds: float = 20.0) -> bool:
	return await _until(func() -> bool: return game.phase == phase, seconds)


func _at_dawn(game: HllGame) -> bool:
	return (
		game.household != null
		and game.household.mode == HllHousehold.Mode.DAWN
		and game.household.process_mode != Node.PROCESS_MODE_DISABLED
	)


func _household_awake(game: HllGame) -> bool:
	return game.household.process_mode != Node.PROCESS_MODE_DISABLED


func _menu_open(menu: HllMoveMenu, who: String) -> bool:
	return menu.is_open and menu.title == who


func _put(game: HllGame, pos: Vector2) -> void:
	game.household.baby.position = pos
	game.home.host.place(game.home.actor, pos)


## One real day of the game: the day, the bedtime, the climb out of the crib, a won night, the
## dawn and the results card. The game saves at the end of the morning.
func _play_real_day(game: HllGame) -> void:
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	await _answer_stories(game)
	game.home.adopt_story()
	game.household.time_left = 0.0
	assert_bool(await _in_phase(game, Phase.Id.BEDTIME)).is_true()
	await _answer_stories(game)
	assert_bool(await _until(_household_awake.bind(game))).is_true()
	for i in HllHouseholdTuning.load_default().climb_steps:
		game.home.advance(1.0)
		game.home.host.act(
			game.home.actor,
			{"id": "climb_%d_%d" % [game.campaign.day_index, i], "verb": "climb", "at": "crib"}
		)
	_put(game, HllHouseLayout.FRONT_DOOR)
	assert_bool(await _in_phase(game, Phase.Id.NIGHT)).is_true()
	await _answer_stories(game)
	assert_bool(await _until(func() -> bool: return game.battle != null)).is_true()
	game.battle.engine.fighter(game.battle.enemy.id).hp = 0
	for who in ["Ana", "Bo"]:
		var menu: HllMoveMenu = game.battle.get_node("Menu")
		assert_bool(await _until(_menu_open.bind(menu, who))).is_true()
		var entry: Dictionary = menu.entries[2]
		menu.close()
		menu.picked.emit(entry)
	assert_bool(await _in_phase(game, Phase.Id.MORNING, 90.0)).is_true()
	await _answer_stories(game)
	assert_bool(await _until(_at_dawn.bind(game))).is_true()
	_put(game, game.household.position_of(&"crib"))
	assert_bool(game.household.interact_with(&"crib")).is_true()
	assert_bool(await _until(func() -> bool: return game.results != null)).is_true()


## The game and a driver both resume the save at HllSave.PATH (the driver from a copy): neither
## gives a notice, both are on the same day and both hold the same sections. Returns the driver.
func _resume_both(what: String) -> HllCampaignDriver:
	var resumed := _game()
	resumed.start_solo(true)
	assert_str(resumed.load_notice).is_empty()
	var twin := _driver(3, "smoke_twin")
	HllSaveStore.delete(twin.save_path)
	assert_int(DirAccess.copy_absolute(HllSave.PATH, twin.save_path)).is_equal(OK)
	assert_str(twin.resume()).is_empty()
	assert_array(twin.problems).is_empty()
	assert_int(resumed.campaign.day_index).is_equal(twin.campaign.day_index)
	_assert_same_saves(resumed.payload_now(), twin, what)
	resumed.free()
	return twin


## The driver and the game agree on the save in both directions: the days the driver played
## load in the game as they are saved, and a day the real game played loads in the driver.
func test_the_game_loop_and_the_driver_agree_on_the_saves_of_a_few_days() -> void:
	var driver := _driver(SEEDS[0], "smoke")
	driver.start_new()
	for i in SMOKE_DAYS:
		driver.play_day()
	assert_array(driver.problems).is_empty()
	assert_int(DirAccess.copy_absolute(driver.save_path, HllSave.PATH)).is_equal(OK)
	var twin := _resume_both("the driver's save")
	assert_int(twin.campaign.day_index).is_equal(driver.campaign.day_index)
	await get_tree().process_frame
	# A day of the real game, then the driver resumes what the game saved.
	HllSave.delete()
	var played := _game()
	played.start_solo(false, 3)
	await _play_real_day(played)
	assert_int(played.campaign.day_index).is_equal(1)
	assert_bool(HllSave.exists()).is_true()
	played.free()
	await get_tree().process_frame
	var other := _resume_both("the game's save")
	assert_int(other.campaign.day_index).is_equal(1)
	for i in SMOKE_DAYS:
		other.play_day()
	assert_array(other.problems).is_empty()
