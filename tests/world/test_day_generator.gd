extends GdUnitTestSuite
## The day generator: days built from parts, scored by novelty, never the same plan twice.

const DAYS: int = 100

var registry: HllRegistry
var generator: HllDayGenerator
var unlocks: HllUnlocks
var memory: HllWorldMemory
var novelty: HllNoveltyPort


func before_test() -> void:
	registry = HllWorldFixtures.registry()
	generator = HllDayGenerator.new(registry)
	unlocks = HllUnlocks.new()
	memory = HllWorldMemory.new()
	novelty = HllNoveltyPort.new()


func _plan(p_seed: int, day: int) -> Dictionary:
	var made := generator.generate(p_seed, day, unlocks, memory, novelty, {})
	assert_str(made.error).is_empty()
	return made.plan


func test_a_plan_has_every_required_part() -> void:
	var plan := _plan(1, 3)
	for field in ["weather", "parent_mood", "schedule"]:
		assert_str(String(plan[field])).is_not_empty()
	assert_array(plan["visitors"]).is_not_empty()
	assert_array(plan["modifiers"]).is_not_empty()
	for field in ["who", "deed", "fallout"]:
		(
			assert_bool(
				registry.has(HllWorldContent.KIND_DAY_PART, StringName(plan["incident"][field]))
			)
			. is_true()
		)
	assert_int(plan["day"]).is_equal(3)


func test_same_seed_and_state_give_the_same_plan() -> void:
	assert_dict(_plan(5, 10)).is_equal(_plan(5, 10))


func test_other_seeds_and_days_give_other_plans() -> void:
	assert_int(_plan(5, 10)["key"]).is_not_equal(_plan(6, 10)["key"])
	assert_int(_plan(5, 10)["key"]).is_not_equal(_plan(5, 11)["key"])


func test_generating_does_not_change_anything_passed_in() -> void:
	var before_memory := memory.to_dict()
	var before_novelty := novelty.to_dict()
	var seen: Dictionary = {}
	generator.generate(3, 4, unlocks, memory, novelty, seen)
	assert_dict(memory.to_dict()).is_equal(before_memory)
	assert_dict(novelty.to_dict()).is_equal(before_novelty)
	assert_dict(seen).is_empty()
	assert_int(unlocks.count()).is_equal(0)


func test_100_seeded_days_never_repeat_a_plan() -> void:
	for seed_value in [1, 2, 3]:
		var world := HllWorld.new(registry, seed_value)
		var keys: Dictionary = {}
		var incidents: Dictionary = {}
		for day in DAYS:
			var made := world.begin_day(day)
			assert_str(made.error).is_empty()
			var key := int(made.plan["key"])
			(
				assert_bool(keys.has(key))
				. override_failure_message("seed %d day %d repeats a plan" % [seed_value, day])
				. is_false()
			)
			keys[key] = true
			incidents[JSON.stringify(made.plan["incident"])] = true
			world.record(&"climbed", 1)
		# The incident is a sentence built from three parts. It repeats rarely, if at all.
		assert_int(incidents.size()).is_greater(DAYS * 9 / 10)


func test_days_differ_in_more_than_a_single_part() -> void:
	var world := HllWorld.new(registry, 11)
	var previous: Array[String] = []
	for day in 40:
		var ids := HllWorldFixtures.part_ids(world.begin_day(day).plan)
		if day > 0:
			var shared := 0
			for id in ids:
				if previous.has(id):
					shared += 1
			assert_int(shared).is_less(ids.size())
		previous = ids


func test_novelty_makes_every_part_get_used() -> void:
	var world := HllWorld.new(registry, 21)
	var used: Dictionary = {}
	for day in 100:
		for id in HllWorldFixtures.part_ids(world.begin_day(day).plan):
			used[id] = true
	for slot: StringName in [&"weather", &"parent_mood", &"schedule", &"modifier"]:
		for part in generator.parts_in(slot):
			if part.requires_unlock == &"":
				(
					assert_bool(used.has(String(part.id)))
					. override_failure_message("never used: %s" % part.id)
					. is_true()
				)


func test_locked_parts_wait_for_their_unlock() -> void:
	var world := HllWorld.new(registry, 4)
	for day in 60:
		var plan := world.begin_day(day).plan
		for id in HllWorldFixtures.part_ids(plan):
			var part := (
				registry.get_resource(HllWorldContent.KIND_DAY_PART, StringName(id)) as HllDayPart
			)
			if part.requires_unlock != &"":
				assert_bool(world.unlocks.is_unlocked(part.requires_unlock)).is_true()
	var seen_late := false
	world.unlocks.grant(&"area_street", "test")
	world.unlocks.grant(&"area_yard", "test")
	for day in range(60, 200):
		for id in HllWorldFixtures.part_ids(world.begin_day(day).plan):
			if id in ["visitor_ice_cream", "special_event_pet_parade", "special_event_sprinkler"]:
				seen_late = true
	assert_bool(seen_late).is_true()


func test_tags_that_clash_never_share_a_day() -> void:
	var world := HllWorld.new(registry, 8)
	for day in 150:
		var plan := world.begin_day(day).plan
		var ids := HllWorldFixtures.part_ids(plan)
		if "weather_thunder" in ids or "weather_hail" in ids:
			for id in ids:
				var part := (
					registry.get_resource(HllWorldContent.KIND_DAY_PART, StringName(id))
					as HllDayPart
				)
				(
					assert_bool(part.tags.has(&"outdoor"))
					. override_failure_message("day %d: %s in a storm" % [day, id])
					. is_false()
				)


func test_holidays_fall_on_their_calendar_day() -> void:
	for part in generator.parts_in(&"holiday"):
		var plan := _plan(2, part.calendar_day)
		assert_str(String(plan["holiday"])).is_equal(String(part.id))
		var next_year := _plan(2, part.calendar_day + HllDayGenerator.YEAR_DAYS)
		assert_str(String(next_year["holiday"])).is_equal(String(part.id))
	assert_str(String(_plan(2, 1)["holiday"])).is_empty()


func test_neighbours_are_new_or_known_and_remember() -> void:
	var world := HllWorld.new(registry, 33)
	var met_before := 0
	var met_new := 0
	for day in 120:
		var plan := world.begin_day(day).plan
		var neighbour: Dictionary = plan["neighbour"]
		if neighbour.is_empty():
			continue
		assert_bool(world.memory.has_neighbour(StringName(neighbour["id"]))).is_true()
		if bool(neighbour["is_new"]):
			met_new += 1
		else:
			met_before += 1
			assert_str(String(neighbour["name"])).is_equal(
				String(world.memory.neighbour(StringName(neighbour["id"]))["name"])
			)
		world.remember_deed(StringName(neighbour["id"]), &"deed_bubbles")
	assert_int(met_new).is_greater(0)
	assert_int(met_before).is_greater(0)


func test_a_neighbour_who_remembers_says_so() -> void:
	memory.add_neighbour(&"neighbour_1", "Mabel Crumb", &"neighbour_trait_nosy", 0)
	memory.remember(&"neighbour_1", &"deed_applesauce", -5, 1)
	var plan := {
		"neighbour":
		{
			"id": "neighbour_1",
			"name": "Mabel Crumb",
			"trait": "x",
			"is_new": false,
			"opinion": -15,
			"recall": {"deed": "deed_applesauce", "day": 1, "weight": -5, "generation": 1},
		},
		"holiday": "",
		"special_event": "",
		"weather": "weather_sunny",
		"parent_mood": "parent_mood_coffee",
		"schedule": "schedule_nap",
	}
	var lines := generator.describe(plan)
	var found := false
	for line in lines:
		if (
			line.begins_with("Mabel Crumb stops by, still sore")
			and line.contains("painted the mailbox with applesauce")
		):
			found = true
	assert_bool(found).is_true()


func test_novelty_backend_is_used_when_present() -> void:
	var backend := FakeBackend.new()
	novelty.backend = backend
	_plan(1, 1)
	assert_int(backend.scored).is_greater(0)
	novelty.mark(&"day_weather", "weather_sunny")
	assert_int(backend.marked).is_equal(1)
	assert_int(novelty.size()).is_equal(0)


func test_a_backend_without_the_interface_falls_back_to_local_counts() -> void:
	novelty.backend = RefCounted.new()
	novelty.mark(&"day_weather", "weather_sunny")
	assert_float(novelty.score(&"day_weather", "weather_sunny")).is_equal(0.5)
	assert_float(novelty.score(&"day_weather", "weather_fog")).is_equal(1.0)


func test_fresh_picks_are_preferred() -> void:
	var stale := HllNoveltyPort.new()
	for part in generator.parts_in(&"weather"):
		if part.id != &"weather_fog":
			for _i in 100:
				stale.mark(&"day_weather", String(part.id))
	var fog := 0
	for day in 30:
		var made := generator.generate(9, day, unlocks, memory, stale, {})
		if made.plan["weather"] == "weather_fog":
			fog += 1
	assert_int(fog).is_greater(22)


func test_every_plan_seen_is_refused_and_the_next_best_is_used() -> void:
	var first := _plan(6, 6)
	var seen := {int(first["key"]): true}
	var second := generator.generate(6, 6, unlocks, memory, novelty, seen)
	assert_str(second.error).is_empty()
	assert_int(second.plan["key"]).is_not_equal(first["key"])


func test_no_parts_means_a_clear_error() -> void:
	var empty := HllRegistry.new()
	HllWorldContent.declare_into(empty)
	var made := HllDayGenerator.new(empty).generate(1, 1, unlocks, memory, novelty, {})
	assert_bool(made.ok()).is_false()
	assert_dict(made.plan).is_empty()


func test_effects_are_sums_of_the_parts_and_stay_bounded() -> void:
	var plan := _plan(12, 20)
	for key: String in plan["effects"]:
		assert_float(absf(float(plan["effects"][key]))).is_less_equal(HllDayPart.MAX_EFFECT)


func test_the_title_prefers_a_holiday() -> void:
	var holiday := _plan(2, 7)
	assert_str(generator.title(holiday)).is_equal("Pancake Day")
	assert_str(generator.title(_plan(2, 1))).is_not_empty()


## A stand-in for the shared novelty history.
class FakeBackend:
	extends RefCounted
	var scored: int = 0
	var marked: int = 0

	func score(_kind: StringName, _key: String) -> float:
		scored += 1
		return 0.75

	func mark(_kind: StringName, _key: String) -> void:
		marked += 1
