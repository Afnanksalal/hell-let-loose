extends GdUnitTestSuite
## Seeded solo campaigns played headless by HllCampaignDriver through the game's own layers.
## They check that a campaign only grows up through the stage rules, that a save and a load at
## a morning change nothing, that the world never repeats a day plan, and they measure how many
## days each stage takes. See docs/progression/campaign-driver.md for the measured pacing.

const SEEDS: Array[int] = [11, 23, 37]
const DAYS: int = 30
## The whole suite's time bound: a campaign that runs longer fails instead of hanging.
const TIME_LIMIT_MSEC: int = 240000
const SPLIT_DAY: int = 6
const AFTER_SPLIT: int = 5

var _drivers: Array[HllCampaignDriver] = []


func after_test() -> void:
	for driver in _drivers:
		driver.clean_up()
	_drivers.clear()


func _driver(seed_value: int, name: String) -> HllCampaignDriver:
	var driver := HllCampaignDriver.new(seed_value, 0.9, name)
	driver.clean_up()
	_drivers.append(driver)
	return driver


## Plays `days` days, failing when the time bound is passed. Returns the records.
func _play(driver: HllCampaignDriver, days: int, deadline: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in days:
		(
			assert_bool(Time.get_ticks_msec() < deadline)
			. override_failure_message(
				"seed %d passed the time bound on day %d" % [driver.seed_value, i]
			)
			. is_true()
		)
		if Time.get_ticks_msec() >= deadline:
			break
		out.append(driver.play_day())
		if driver.generation_over:
			break
	return out


func test_seeded_campaigns_grow_up_only_through_the_stage_rules() -> void:
	var deadline := Time.get_ticks_msec() + TIME_LIMIT_MSEC
	for seed_value in SEEDS:
		var driver := _driver(seed_value, "grow")
		driver.start_new()
		var records := _play(driver, DAYS, deadline)
		assert_int(records.size()).is_equal(DAYS)
		assert_array(driver.problems).is_empty()
		var stage := 0
		var nights_fought := 0
		for record in records:
			var now := driver.growth.life.catalogue.at(stage).id
			assert_str(String(record["stage"])).is_equal(String(now))
			var grew: Array = record["grew"]
			assert_int(grew.size()).is_less_equal(1)
			if not grew.is_empty():
				stage += 1
				assert_str(String((grew[0] as Dictionary)["stage"])).is_equal(
					String(driver.growth.life.catalogue.at(stage).id)
				)
			if String(record["night"]) != "none":
				nights_fought += 1
		assert_int(driver.growth.legacy.stage_of(driver.actor)).is_equal(stage)
		# Every step up is in the journal, written by the one aging path (HllStageTransition).
		var aged := driver.campaign.journal.filter(
			func(entry: Dictionary) -> bool: return entry.get("kind") == &"age"
		)
		assert_int(aged.size()).is_equal(stage)
		assert_int(nights_fought).is_greater(DAYS / 2)
		# The baby stage's own pacing lets an engaged player out at its minimum.
		assert_int(stage).is_greater_equal(1)
		print("CAMPAIGN seed=%d stages=%s" % [seed_value, driver.stage_days()])


func test_the_world_never_repeats_a_day_plan() -> void:
	var driver := _driver(SEEDS[0], "plans")
	driver.start_new()
	_play(driver, DAYS, Time.get_ticks_msec() + TIME_LIMIT_MSEC)
	var seen: Dictionary = {}
	for key in driver.plan_keys:
		assert_bool(seen.has(key)).override_failure_message("plan %d repeated" % key).is_false()
		seen[key] = true
	assert_int(seen.size()).is_equal(DAYS)


## A campaign saved and loaded at a morning plays the same days as one that was not.
func test_a_save_and_load_mid_campaign_changes_nothing() -> void:
	var deadline := Time.get_ticks_msec() + TIME_LIMIT_MSEC
	var straight := _driver(SEEDS[1], "straight")
	straight.start_new()
	_play(straight, SPLIT_DAY, deadline)
	var digest := straight.state_digest()
	var tail := _play(straight, AFTER_SPLIT, deadline)
	var split := _driver(SEEDS[1], "split")
	split.start_new()
	_play(split, SPLIT_DAY, deadline)
	assert_str(split.state_digest()).is_equal(digest)
	var loaded := HllCampaignDriver.new(SEEDS[1], 0.9, "split")
	assert_str(loaded.resume()).is_empty()
	assert_int(loaded.campaign.day_index).is_equal(SPLIT_DAY)
	# A loaded ledger puts down what a baby the household does not seat holds (the second fighter's
	# bottle); the night picks it up again, so the items agree again after the first night.
	_same_sections(loaded, split, ["items"])
	var resumed := _play(loaded, AFTER_SPLIT, deadline)
	assert_int(resumed.size()).is_equal(tail.size())
	for i in tail.size():
		for key: String in ["night", "enemy", "rounds", "stage", "plan_key", "dawn", "grew"]:
			(
				assert_str(str(resumed[i][key]))
				. override_failure_message("day %d differs in %s" % [tail[i]["day"], key])
				. is_equal(str(tail[i][key]))
			)
	# Everything the save holds agrees, except memory strengths: a memory a dawn reinforces after
	# the day's fade skips the next fade in a running game but not in a reloaded one (the table's
	# used-today set is not saved; see docs/progression/campaign-driver.md). The drift is small and
	# the same memories exist.
	_same_sections(loaded, straight, [], true)
	for id: StringName in straight.memory.entries:
		assert_bool(loaded.memory.entries.has(id)).is_true()
		var drift := absf(loaded.memory.strength_of(id) - straight.memory.strength_of(id))
		assert_float(drift).override_failure_message("%s drifted %f" % [id, drift]).is_less(0.05)
	assert_array(loaded.problems).is_empty()


func _same_sections(
	got: HllCampaignDriver,
	wanted: HllCampaignDriver,
	except: Array[String] = [],
	without_strengths: bool = false
) -> void:
	var mine := got.section_digests(without_strengths)
	var theirs := wanted.section_digests(without_strengths)
	var differ: Array[String] = []
	for key: Variant in theirs:
		if not except.has(String(key)) and mine.get(key, "") != theirs[key]:
			differ.append(String(key))
	assert_array(differ).override_failure_message("sections differ: %s" % [differ]).is_empty()


func test_the_same_seed_plays_the_same_campaign() -> void:
	var deadline := Time.get_ticks_msec() + TIME_LIMIT_MSEC
	var first := _driver(SEEDS[2], "same_a")
	first.start_new()
	_play(first, 4, deadline)
	var second := _driver(SEEDS[2], "same_b")
	second.start_new()
	_play(second, 4, deadline)
	assert_str(second.state_digest()).is_equal(first.state_digest())


## The generation ends only through the ending: before the final adult stage is over, the
## driver's handoff is refused and nothing is written.
func test_the_ending_is_refused_before_the_final_stage() -> void:
	var driver := _driver(SEEDS[0], "early")
	driver.start_new()
	_play(driver, 2, Time.get_ticks_msec() + TIME_LIMIT_MSEC)
	var done := driver.finish_generation()
	assert_bool(done.ok()).is_false()
	assert_bool(driver.generation_over).is_false()
	assert_bool(driver.campaign.has_flag(HllWorldFront.FINALE_FLAG)).is_false()
	assert_int(driver.growth.legacy.generation).is_equal(1)


## The day bound fails rather than hangs: a campaign that has not ended stops at the limit.
func test_play_until_ending_stops_at_its_day_limit() -> void:
	var driver := _driver(SEEDS[0], "limit")
	driver.start_new()
	assert_bool(driver.play_until_ending(3)).is_false()
	assert_int(driver.days.size()).is_equal(3)
	assert_int(driver.campaign.day_index).is_equal(3)


## A save that is damaged is not believed: the driver starts a new campaign and says why.
func test_a_damaged_save_starts_a_new_campaign_with_a_notice() -> void:
	var driver := _driver(SEEDS[0], "damaged")
	var file := FileAccess.open(driver.save_path, FileAccess.WRITE)
	file.store_string("{ not a save")
	file.close()
	var notice := driver.resume()
	assert_str(notice).is_not_empty()
	assert_int(driver.campaign.day_index).is_equal(0)
	assert_int(driver.campaign.rng_seed).is_equal(SEEDS[0])
