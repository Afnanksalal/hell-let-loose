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
## What starting from the handoff's save says about its stand-in household.
const KNOWN_HANDOFF_NOTICE: String = "the saved household was not used: %s"
const KNOWN_HANDOFF_REASON: String = "the saved babies are not these babies"
const STAGES: Array[String] = ["baby", "toddler", "kid", "teen", "adult"]

var _drivers: Array[HllCampaignDriver] = []


func after_test() -> void:
	for driver in _drivers:
		driver.clean_up()
	_drivers.clear()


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
	# Upgrades are the one thing besides cosmetics the transfer data (inheritance.json, D087)
	# still lets through; nothing is carried that the first generation did not own.
	for upgrade in next.growth.progress.upgrades:
		assert_bool(driver.growth.progress.owns_upgrade(upgrade)).is_true()
	# No memory is carried: a new baby starts with none.
	assert_dict(next.memory.entries).is_empty()
	assert_dict(next.habits.entries).is_empty()
	var gear := next.growth.life.gear
	assert_dict(gear.ingredients).is_empty()
	for item in gear.items:
		assert_str(String(item.kind)).is_equal("cosmetic")
		assert_int(item.heirloom).is_greater(0)
	assert_float(next.growth.life.stage_book.earned.memories).is_equal(0.0)
	# The new generation plays on. The handoff's household is a stand-in the game does not use:
	# HllGame warns about it and starts a new household, and so does the driver.
	for i in 3:
		next.play_day()
	assert_array(next.problems).is_equal([KNOWN_HANDOFF_NOTICE % KNOWN_HANDOFF_REASON])
	assert_str(String(next.days[0]["stage"])).is_equal("baby")
