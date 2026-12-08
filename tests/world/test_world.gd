# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## HllWorld: the host-owned whole, its requests, its saved section and its content.

const SEED: int = 20261208
const ITERATIONS: int = 150

var world: HllWorld


func before_test() -> void:
	world = HllWorldFixtures.world(7)


# --- content -------------------------------------------------------------------------


func test_the_shipped_content_is_consistent() -> void:
	var problems := HllContent.check()
	assert_array(problems).override_failure_message("\n".join(problems)).is_empty()


func test_world_content_has_enough_to_play_with() -> void:
	var registry := HllWorldFixtures.registry()
	assert_int(registry.count(HllWorldContent.KIND_UNLOCK)).is_greater_equal(35)
	assert_int(registry.count(HllWorldContent.KIND_DAY_PART)).is_greater_equal(150)
	var categories: Dictionary = {}
	for id in registry.ids(HllWorldContent.KIND_UNLOCK):
		var rule := registry.get_resource(HllWorldContent.KIND_UNLOCK, id) as HllUnlockRule
		categories[rule.category] = true
	for category in HllUnlockRule.CATEGORIES:
		assert_bool(categories.has(category)).is_true()


func test_validation_catches_bad_content() -> void:
	var registry := HllRegistry.new()
	HllWorldContent.declare_into(registry)
	var by_time := HllUnlockRule.new()
	by_time.id = &"room_by_time"
	by_time.category = &"room"
	by_time.display_name = "By Time"
	registry.add(HllWorldContent.KIND_UNLOCK, by_time)
	var loop_a := HllUnlockRule.new()
	loop_a.id = &"verb_a"
	loop_a.category = &"verb"
	loop_a.display_name = "A"
	loop_a.event = &"poke"
	loop_a.reason = "x"
	loop_a.requires = [&"verb_b"]
	var loop_b := HllUnlockRule.new()
	loop_b.id = &"verb_b"
	loop_b.category = &"verb"
	loop_b.display_name = "B"
	loop_b.event = &"poke"
	loop_b.reason = "x"
	loop_b.requires = [&"verb_a"]
	registry.add(HllWorldContent.KIND_UNLOCK, loop_a)
	registry.add(HllWorldContent.KIND_UNLOCK, loop_b)
	var wrong := HllDayPart.new()
	wrong.id = &"weather_x"
	wrong.slot = &"modifier"
	wrong.display_name = "X"
	wrong.calendar_day = 3
	wrong.effects = {"too_big": 99.0}
	registry.add(HllWorldContent.KIND_DAY_PART, wrong)
	var text := "\n".join(HllWorldContent.validate(registry))
	assert_str(text).contains("never comes from time alone")
	assert_str(text).contains("requirements loop back")
	assert_str(text).contains("id must start with 'modifier_'")
	assert_str(text).contains("only a holiday has a calendar_day")
	assert_str(text).contains("effect 'too_big'")
	assert_str(text).contains("slot 'weather': needs at least")


# --- a day --------------------------------------------------------------------------


func test_begin_day_is_idempotent_and_refuses_the_past() -> void:
	var first := world.begin_day(5)
	assert_bool(first.ok()).is_true()
	var again := world.begin_day(5)
	assert_dict(again.plan).is_equal(first.plan)
	var before := world.to_dict()
	assert_bool(world.begin_day(4).ok()).is_false()
	assert_bool(world.begin_day(-1).ok()).is_false()
	assert_bool(world.begin_day(HllSaveCodec.MAX_DAY + 1).ok()).is_false()
	assert_dict(world.to_dict()).is_equal(before)
	assert_bool(world.begin_day(6).ok()).is_true()


func test_a_visiting_neighbour_is_added_once() -> void:
	var seen: Dictionary = {}
	for day in 30:
		var plan := world.begin_day(day).plan
		world.begin_day(day)
		var neighbour: Dictionary = plan["neighbour"]
		if not neighbour.is_empty():
			seen[neighbour["id"]] = true
	assert_int(world.memory.neighbours.size()).is_equal(seen.size())


func test_two_worlds_with_one_seed_live_the_same_days() -> void:
	var other := HllWorldFixtures.world(7)
	for day in 30:
		assert_dict(world.begin_day(day).plan).is_equal(other.begin_day(day).plan)
		world.record(&"climbed", 1)
		other.record(&"climbed", 1)


func test_the_party_changes_the_days_it_gets() -> void:
	var quiet := HllWorldFixtures.world(7)
	var busy := HllWorldFixtures.world(7)
	for event in busy.tree.events():
		busy.record(event, HllDiscoveryTree.MAX_STEP)
	var differ := 0
	for day in 40:
		if quiet.begin_day(day).plan["key"] != busy.begin_day(day).plan["key"]:
			differ += 1
	assert_int(differ).is_greater(30)


# --- memory and the house -----------------------------------------------------------


func test_deeds_marks_and_heirlooms_go_through_the_content() -> void:
	var plan := world.begin_day(2).plan
	var neighbour: Dictionary = plan["neighbour"]
	if neighbour.is_empty():
		for day in range(3, 40):
			neighbour = world.begin_day(day).plan["neighbour"]
			if not neighbour.is_empty():
				break
	var id := StringName(neighbour["id"])
	assert_str(world.remember_deed(id, &"deed_sandcastle")).is_empty()
	assert_int(world.memory.neighbour(id)["opinion"]).is_greater(0)
	assert_str(world.remember_deed(id, &"weather_sunny")).is_not_empty()
	assert_str(world.remember_deed(&"neighbour_99", &"deed_sandcastle")).is_not_empty()
	assert_str(world.leave_mark(&"house_mark_crayon_wall", "baby art")).is_empty()
	assert_str(world.leave_mark(&"weather_sunny", "x")).is_not_empty()
	assert_str(world.hand_down(&"heirloom_spoon", "first bite")).is_empty()
	assert_str(world.hand_down(&"heirloom_spoon", "again")).is_not_empty()
	assert_str(world.hand_down(&"deed_sandcastle", "x")).is_not_empty()


func test_a_mark_needs_its_room_to_be_open() -> void:
	assert_str(world.leave_mark(&"house_mark_toast_ceiling", "x")).is_empty()
	assert_str(world.leave_mark(&"house_mark_sock_hole", "x")).is_empty()
	# Rooms from the discovery tree: the attic is closed until the party earns it.
	var part := HllDayPart.new()
	part.id = &"house_mark_attic_scratch"
	part.slot = &"house_mark"
	part.room = &"attic"
	part.display_name = "Scratch"
	var registry := HllContent.load_all()
	registry.add(HllWorldContent.KIND_DAY_PART, part)
	var other := HllWorld.new(registry, 1)
	assert_str(other.leave_mark(&"house_mark_attic_scratch", "x")).is_not_empty()
	other.unlocks.grant(&"room_attic", "test")
	assert_str(other.leave_mark(&"house_mark_attic_scratch", "x")).is_empty()


func test_repairs_need_the_verb_and_leave_a_scar() -> void:
	world.leave_mark(&"house_mark_door_dent", "a truck")
	assert_str(world.repair_mark(0)).is_not_empty()
	world.record(&"watched_repair", 2)
	assert_bool(world.unlocks.is_unlocked(&"verb_fix_things")).is_true()
	assert_str(world.repair_mark(0)).is_empty()
	assert_bool(world.memory.house.marks[0]["repaired"]).is_true()
	assert_str(world.repair_mark(0)).is_not_empty()
	assert_str(world.repair_mark(5)).is_not_empty()


func test_a_keepsake_mark_cannot_be_repaired() -> void:
	world.unlocks.grant(&"verb_fix_things", "test")
	world.leave_mark(&"house_mark_growth_chart", "a tall year")
	assert_str(world.repair_mark(0)).contains("cannot be repaired")


func test_ending_a_generation_clears_the_day_and_keeps_the_house() -> void:
	world.begin_day(3)
	world.leave_mark(&"house_mark_door_dent", "a truck")
	assert_str(world.end_generation()).is_empty()
	assert_dict(world.plan).is_empty()
	assert_int(world.memory.generation).is_equal(2)
	assert_int(world.memory.house.marks.size()).is_equal(1)
	assert_bool(world.begin_day(4).ok()).is_true()


# --- requests -----------------------------------------------------------------------


func test_handle_repair_and_progress() -> void:
	world.unlocks.grant(&"verb_fix_things", "test")
	world.leave_mark(&"house_mark_door_dent", "a truck")
	var done := world.handle({"op": "repair_mark", "mark": 0})
	assert_bool(done["ok"]).is_true()
	var info := world.handle({"op": "progress", "id": "room_attic"})
	assert_bool(info["ok"]).is_true()
	assert_int(info["progress"]["need"]).is_equal(3)
	assert_bool(world.handle({"op": "progress", "id": "no_such_unlock"})["ok"]).is_false()


func test_handle_refuses_bad_requests_and_changes_nothing() -> void:
	world.unlocks.grant(&"verb_fix_things", "test")
	world.leave_mark(&"house_mark_door_dent", "a truck")
	var before := world.to_dict()
	var bad: Array[Variant] = [
		null,
		"repair_mark",
		[],
		{},
		{"op": 4},
		{"op": ""},
		{"op": "x".repeat(50)},
		{"op": "teleport"},
		{"op": "repair_mark"},
		{"op": "repair_mark", "mark": -1},
		{"op": "repair_mark", "mark": 64},
		{"op": "repair_mark", "mark": "0"},
		{"op": "repair_mark", "mark": 0.5},
		{"op": "repair_mark", "mark": 0, "extra": 1},
		{"op": "progress"},
		{"op": "progress", "id": "Bad Id"},
		{"op": "progress", "id": "x".repeat(65)},
		{"op": "repair_mark", "mark": 7},
	]
	for payload: Variant in bad:
		var answer := world.handle(payload)
		assert_bool(answer["ok"]).is_false()
	assert_dict(world.to_dict()).is_equal(before)
	assert_bool(world.handle({"op": "repair_mark", "mark": 0})["ok"]).is_true()


func test_a_duplicate_repair_request_does_nothing_the_second_time() -> void:
	world.unlocks.grant(&"verb_fix_things", "test")
	world.leave_mark(&"house_mark_door_dent", "a truck")
	assert_bool(world.handle({"op": "repair_mark", "mark": 0})["ok"]).is_true()
	var before := world.to_dict()
	assert_bool(world.handle({"op": "repair_mark", "mark": 0})["ok"]).is_false()
	assert_dict(world.to_dict()).is_equal(before)


# --- saving -------------------------------------------------------------------------


func _lived_in_world() -> HllWorld:
	var lived := HllWorldFixtures.world(99)
	for day in 25:
		var plan := lived.begin_day(day).plan
		lived.record(&"climbed", 2)
		lived.record(&"hid", 1)
		if not plan["neighbour"].is_empty():
			lived.remember_deed(StringName(plan["neighbour"]["id"]), &"deed_fence")
	lived.leave_mark(&"house_mark_cracked_tile", "a pan")
	lived.hand_down(&"heirloom_bib", "messy dinner")
	return lived


func test_default_section_matches_a_new_world_and_the_schema() -> void:
	var fresh := HllWorld.new(HllWorldFixtures.registry(), 0)
	var section := HllWorld.default_section()
	assert_str(HllSchema.validate(section, HllWorld.schema())).is_empty()
	var loaded := HllWorld.from_dict(HllWorldFixtures.registry(), section)
	assert_str(loaded.load_error).is_empty()
	assert_dict(loaded.to_dict()["memory"]).is_equal(fresh.to_dict()["memory"])
	assert_array(loaded.unlocks.ids()).is_equal(fresh.unlocks.ids())


func test_a_lived_in_world_round_trips_through_save_text() -> void:
	var lived := _lived_in_world()
	var data := HllWorldFixtures.through_save_text(lived.to_dict())
	assert_str(HllSchema.validate(data, HllWorld.schema())).is_empty()
	var loaded := HllWorld.from_dict(HllWorldFixtures.registry(), data)
	assert_str(loaded.load_error).is_empty()
	assert_dict(HllWorldFixtures.through_save_text(loaded.to_dict())).is_equal(data)
	assert_array(loaded.unlocks.in_order()).is_equal(lived.unlocks.in_order())


func test_a_loaded_world_lives_on_like_the_original() -> void:
	var lived := _lived_in_world()
	var loaded := HllWorld.from_dict(
		HllWorldFixtures.registry(), HllWorldFixtures.through_save_text(lived.to_dict())
	)
	for day in range(25, 60):
		var a := lived.begin_day(day).plan
		var b := loaded.begin_day(day).plan
		assert_int(int(a["key"])).is_equal(int(b["key"]))
		assert_array(HllWorldFixtures.part_ids(a)).is_equal(HllWorldFixtures.part_ids(b))


func test_a_loaded_world_never_repeats_a_day_it_already_lived() -> void:
	var lived := _lived_in_world()
	var past: Dictionary = {}
	for key: Variant in lived.to_dict()["plan_keys"]:
		past[int(key)] = true
	var loaded := HllWorld.from_dict(
		HllWorldFixtures.registry(), HllWorldFixtures.through_save_text(lived.to_dict())
	)
	for day in range(25, 125):
		var key := int(loaded.begin_day(day).plan["key"])
		assert_bool(past.has(key)).is_false()
		past[key] = true


func test_damaged_sections_give_a_fresh_world_and_say_why() -> void:
	var good := HllWorldFixtures.through_save_text(_lived_in_world().to_dict())
	var cases: Array[Variant] = [null, [], {}, "world", {"version": 2}]
	var wrong_version := good.duplicate(true)
	wrong_version["version"] = 99
	cases.append(wrong_version)
	var cut := good.duplicate(true)
	cut.erase("memory")
	cases.append(cut)
	var cheat := good.duplicate(true)
	cheat["unlocks"]["entries"]["boss_vacuum"]["seq"] = -3
	cases.append(cheat)
	var half_plan := good.duplicate(true)
	half_plan["plan"].erase("weather")
	cases.append(half_plan)
	for data: Variant in cases:
		var loaded := HllWorld.from_dict(HllWorldFixtures.registry(), data)
		assert_str(loaded.load_error).is_not_empty()
		assert_bool(loaded.unlocks.is_unlocked(&"room_nursery")).is_true()
		assert_bool(loaded.begin_day(0).ok()).is_true()


func test_a_failed_load_leaves_a_running_world_untouched() -> void:
	var lived := _lived_in_world()
	var before := lived.to_dict()
	assert_str(lived.load_dict({"version": 1})).is_not_empty()
	assert_dict(lived.to_dict()).is_equal(before)


func test_new_content_is_picked_up_by_an_old_save() -> void:
	var data := HllWorldFixtures.through_save_text(_lived_in_world().to_dict())
	data["unlocks"]["entries"].erase("room_hall")
	data["counters"]["retired_event"] = 3
	var loaded := HllWorld.from_dict(HllWorldFixtures.registry(), data)
	assert_str(loaded.load_error).is_empty()
	assert_bool(loaded.unlocks.is_unlocked(&"room_hall")).is_true()
	assert_bool(loaded.tree.counters.has(&"retired_event")).is_false()


func test_random_damage_never_builds_a_broken_world() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var good := HllWorldFixtures.through_save_text(_lived_in_world().to_dict())
	for i in HllFuzz.env_iterations(ITERATIONS):
		var data: Variant = HllFuzz.mutate_variant(rng, good, 0.05 + 0.02 * float(i % 10))
		if i % 6 == 0:
			data = HllFuzz.random_variant(rng)
		var loaded := HllWorld.from_dict(HllWorldFixtures.registry(), data)
		assert_str(HllSchema.validate(loaded.to_dict(), HllWorld.schema())).is_empty()
		assert_bool(loaded.unlocks.is_unlocked(&"room_nursery")).is_true()
		assert_bool(loaded.begin_day(HllSaveCodec.MAX_DAY).ok()).is_true()


# --- the household and phase hooks ---------------------------------------------------


func test_hooks_turn_household_verbs_into_discoveries() -> void:
	var hooks := HllWorldHooks.new(world)
	var found: Array[Dictionary] = []
	for _i in 5:
		found.append_array(hooks.on_verb(&"take", &"toy"))
	assert_int(found.size()).is_equal(1)
	assert_str(String(found[0]["id"])).is_equal("verb_throw")
	assert_str(String(found[0]["message"])).starts_with("You discovered Throw because ")
	assert_array(hooks.on_verb(&"dance", &"")).is_empty()
	assert_array(hooks.on_verb(&"hug", &"")).is_empty()
	assert_int(hooks.take_announcements().size()).is_equal(1)
	assert_array(hooks.take_announcements()).is_empty()


func test_hooks_start_a_day_when_the_day_phase_begins() -> void:
	var machine := HllPhaseMachine.new()
	var hooks := HllWorldHooks.new(world)
	hooks.bind_phase_machine(machine)
	hooks.bind_phase_machine(machine)
	machine.start(3)
	assert_int(world.plan["day"]).is_equal(3)
	for _i in 4:
		machine.advance()
	assert_int(world.plan["day"]).is_equal(3)
	machine.advance()
	assert_int(machine.day).is_equal(4)
	assert_int(world.plan["day"]).is_equal(4)


func test_hooks_count_night_outcomes() -> void:
	var hooks := HllWorldHooks.new(world)
	hooks.on_night_outcome(&"won")
	assert_bool(world.unlocks.is_unlocked(&"fight_dodge")).is_true()
	assert_array(hooks.on_night_outcome(&"unknown")).is_empty()
