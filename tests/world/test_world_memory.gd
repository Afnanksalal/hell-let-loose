# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## World memory: neighbours who remember, and a house that changes over generations.

const SEED: int = 20261207
const ITERATIONS: int = 200

var memory: HllWorldMemory


func before_test() -> void:
	memory = HllWorldMemory.new()


func _meet(full_name: String = "Mabel Crumb", day: int = 1) -> StringName:
	var id := memory.preview_neighbour_id()
	assert_str(memory.add_neighbour(id, full_name, &"neighbour_trait_nosy", day)).is_empty()
	return id


func test_neighbours_get_sequential_ids() -> void:
	assert_str(String(memory.preview_neighbour_id())).is_equal("neighbour_1")
	var first := _meet("Mabel Crumb")
	var second := _meet("Gus Quibble")
	assert_str(String(first)).is_equal("neighbour_1")
	assert_str(String(second)).is_equal("neighbour_2")
	assert_array(memory.active_ids()).is_equal([&"neighbour_1", &"neighbour_2"])


func test_a_neighbour_must_be_the_next_id_with_a_unique_name() -> void:
	_meet("Mabel Crumb")
	assert_str(memory.add_neighbour(&"neighbour_9", "Gus Quibble", &"t", 1)).is_not_empty()
	assert_str(memory.add_neighbour(&"neighbour_2", "Mabel Crumb", &"t", 1)).is_not_empty()
	assert_str(memory.add_neighbour(&"neighbour_2", "", &"t", 1)).is_not_empty()
	assert_str(memory.add_neighbour(&"neighbour_2", "x".repeat(65), &"t", 1)).is_not_empty()
	assert_str(memory.add_neighbour(&"neighbour_2", "Gus Quibble", &"Bad Trait", 1)).is_not_empty()
	assert_str(memory.add_neighbour(&"neighbour_2", "Gus Quibble", &"t", -1)).is_not_empty()
	assert_int(memory.neighbours.size()).is_equal(1)
	assert_str(memory.add_neighbour(&"neighbour_2", "Gus Quibble", &"t", 1)).is_empty()


func test_the_street_has_a_cap() -> void:
	for i in HllWorldMemory.MAX_NEIGHBOURS:
		_meet("Person %d" % i)
	assert_bool(memory.can_add_neighbour()).is_false()
	(
		assert_str(memory.add_neighbour(memory.preview_neighbour_id(), "One More", &"t", 1))
		. is_not_empty()
	)


func test_deeds_move_the_opinion_and_are_remembered() -> void:
	var id := _meet()
	assert_str(memory.remember(id, &"deed_sandcastle", 8, 3)).is_empty()
	assert_int(memory.neighbour(id)["opinion"]).is_equal(24)
	assert_str(memory.remember(id, &"deed_applesauce", -5, 4)).is_empty()
	assert_int(memory.neighbour(id)["opinion"]).is_equal(9)
	assert_str(String(memory.strongest_memory(id)["deed"])).is_equal("deed_sandcastle")


func test_opinion_stays_inside_its_range() -> void:
	var id := _meet()
	for i in 40:
		memory.remember(id, &"deed_x", 10, i)
	assert_int(memory.neighbour(id)["opinion"]).is_equal(HllWorldMemory.MAX_OPINION)
	for i in 80:
		memory.remember(id, &"deed_y", -10, 50 + i)
	assert_int(memory.neighbour(id)["opinion"]).is_equal(-HllWorldMemory.MAX_OPINION)


func test_remembering_refuses_bad_input_and_changes_nothing() -> void:
	var id := _meet()
	var before := memory.to_dict()
	assert_str(memory.remember(&"neighbour_7", &"deed_x", 1, 1)).is_not_empty()
	assert_str(memory.remember(id, &"Bad Deed", 1, 1)).is_not_empty()
	assert_str(memory.remember(id, &"deed_x", 11, 1)).is_not_empty()
	assert_str(memory.remember(id, &"deed_x", -11, 1)).is_not_empty()
	assert_str(memory.remember(id, &"deed_x", 1, -1)).is_not_empty()
	assert_dict(memory.to_dict()).is_equal(before)


func test_memories_are_capped_and_the_weakest_goes_first() -> void:
	var id := _meet()
	memory.remember(id, &"deed_small", 1, 1)
	for i in HllWorldMemory.MAX_MEMORIES:
		memory.remember(id, &"deed_big", 5 + (i % 3), 2 + i)
	var list: Array = memory.neighbour(id)["memories"]
	assert_int(list.size()).is_equal(HllWorldMemory.MAX_MEMORIES)
	for entry: Dictionary in list:
		assert_str(String(entry["deed"])).is_equal("deed_big")


func test_visits_are_counted() -> void:
	var id := _meet()
	assert_str(memory.record_visit(id, 5)).is_empty()
	assert_int(memory.neighbour(id)["visits"]).is_equal(1)
	assert_int(memory.neighbour(id)["last_visit"]).is_equal(5)
	assert_str(memory.record_visit(&"neighbour_4", 5)).is_not_empty()


func test_a_generation_cools_opinions_but_keeps_memories() -> void:
	var id := _meet()
	memory.remember(id, &"deed_block_party", 9, 3)
	memory.remember(id, &"deed_parrot", -6, 4)
	var before := memory.neighbour(id)["opinion"] as int
	assert_str(memory.advance_generation()).is_empty()
	assert_int(memory.generation).is_equal(2)
	var after := memory.neighbour(id)
	assert_int(after["opinion"]).is_less(before)
	assert_int(absi(after["opinion"] as int)).is_less(absi(before))
	var weights: Array[int] = []
	for entry: Dictionary in after["memories"]:
		weights.append(entry["weight"])
	assert_array(weights).is_equal([5, -3])


func test_neighbours_retire_after_a_few_generations_but_are_remembered() -> void:
	var id := _meet()
	memory.remember(id, &"deed_fence", 6, 1)
	for _g in HllWorldMemory.RETIRE_AFTER - 1:
		memory.advance_generation()
	assert_bool(memory.is_active(id)).is_true()
	memory.advance_generation()
	assert_bool(memory.is_active(id)).is_false()
	assert_array(memory.active_ids()).is_empty()
	assert_array(memory.retired_ids()).is_equal([id])
	assert_bool(memory.strongest_memory(id).is_empty()).is_false()
	# A new arrival after the old ones left still gets the next id.
	assert_str(String(memory.preview_neighbour_id())).is_equal("neighbour_2")


func test_generation_has_an_end() -> void:
	for _g in HllWorldMemory.MAX_GENERATION - 1:
		assert_str(memory.advance_generation()).is_empty()
	assert_str(memory.advance_generation()).is_not_empty()
	assert_int(memory.generation).is_equal(HllWorldMemory.MAX_GENERATION)


# --- the house ----------------------------------------------------------------------


func test_marks_wear_a_room_until_repaired() -> void:
	(
		assert_str(
			memory.house.add_mark(&"house_mark_crayon_wall", &"nursery", "a very bored baby", 2)
		)
		. is_empty()
	)
	(
		assert_str(memory.house.add_mark(&"house_mark_glitter_corner", &"nursery", "craft hour", 3))
		. is_empty()
	)
	assert_int(memory.house.wear(&"nursery")).is_equal(2)
	assert_int(memory.house.wear(&"kitchen")).is_equal(0)
	assert_str(memory.house.repair(0, &"house_repair_tape", 5)).is_empty()
	assert_int(memory.house.wear(&"nursery")).is_equal(1)
	assert_array(memory.house.mark_indexes(&"nursery")).is_equal([0, 1])
	assert_bool(memory.house.marks[0]["repaired"]).is_true()
	assert_str(String(memory.house.marks[0]["repair_style"])).is_equal("house_repair_tape")


func test_repairs_refuse_bad_requests() -> void:
	memory.house.add_mark(&"house_mark_door_dent", &"hall", "a truck", 1)
	assert_str(memory.house.repair(3, &"house_repair_tape", 2)).is_not_empty()
	assert_str(memory.house.repair(-1, &"house_repair_tape", 2)).is_not_empty()
	assert_str(memory.house.repair(0, &"Bad Style", 2)).is_not_empty()
	assert_str(memory.house.repair(0, &"house_repair_tape", 2)).is_empty()
	assert_str(memory.house.repair(0, &"house_repair_paint", 3)).is_not_empty()
	assert_str(String(memory.house.marks[0]["repair_style"])).is_equal("house_repair_tape")


func test_marks_refuse_bad_input_and_have_a_cap() -> void:
	assert_str(memory.house.add_mark(&"Bad", &"hall", "x", 1)).is_not_empty()
	assert_str(memory.house.add_mark(&"house_mark_a", &"Hall Way", "x", 1)).is_not_empty()
	assert_str(memory.house.add_mark(&"house_mark_a", &"hall", "", 1)).is_not_empty()
	assert_str(memory.house.add_mark(&"house_mark_a", &"hall", "x", -4)).is_not_empty()
	assert_int(memory.house.marks.size()).is_equal(0)
	for i in HllHouseMemory.MAX_MARKS:
		assert_str(memory.house.add_mark(&"house_mark_a", &"hall", "x", i)).is_empty()
	assert_str(memory.house.add_mark(&"house_mark_a", &"hall", "x", 1)).is_not_empty()


func test_marks_survive_generations_and_remember_theirs() -> void:
	memory.house.add_mark(&"house_mark_door_dent", &"hall", "a truck", 1)
	memory.advance_generation()
	memory.house.add_mark(&"house_mark_toast_ceiling", &"kitchen", "breakfast", 40)
	memory.house.repair(0, &"house_repair_glue", 41)
	assert_int(memory.house.marks.size()).is_equal(2)
	assert_int(memory.house.marks[0]["generation"]).is_equal(1)
	assert_int(memory.house.marks[1]["generation"]).is_equal(2)
	assert_bool(memory.house.marks[0]["repaired"]).is_true()


func test_heirlooms_carry_their_generation_and_are_unique() -> void:
	assert_str(memory.house.add_heirloom(&"heirloom_spoon", "first tooth", 4)).is_empty()
	memory.advance_generation()
	assert_str(memory.house.add_heirloom(&"heirloom_crown", "won the fort war", 90)).is_empty()
	assert_str(memory.house.add_heirloom(&"heirloom_spoon", "again", 91)).is_not_empty()
	assert_int(memory.house.heirlooms[0]["generation"]).is_equal(1)
	assert_int(memory.house.heirlooms[1]["generation"]).is_equal(2)
	assert_bool(memory.house.has_heirloom(&"heirloom_crown")).is_true()
	assert_str(memory.house.add_heirloom(&"Bad", "x", 1)).is_not_empty()
	assert_str(memory.house.add_heirloom(&"heirloom_x", "", 1)).is_not_empty()


func test_heirlooms_have_a_cap() -> void:
	for i in HllHouseMemory.MAX_HEIRLOOMS:
		assert_str(memory.house.add_heirloom(StringName("heirloom_%d" % i), "x", 1)).is_empty()
	assert_str(memory.house.add_heirloom(&"heirloom_extra", "x", 1)).is_not_empty()


# --- saving -------------------------------------------------------------------------


func _busy_memory() -> HllWorldMemory:
	var busy := HllWorldMemory.new()
	var id := busy.preview_neighbour_id()
	busy.add_neighbour(id, "Otto Plumtree", &"neighbour_trait_baker", 2)
	busy.remember(id, &"deed_fence", 6, 3)
	busy.record_visit(id, 4)
	busy.house.add_mark(&"house_mark_cracked_tile", &"kitchen", "a dropped pan", 5)
	busy.house.repair(0, &"house_repair_paint", 6)
	busy.house.add_heirloom(&"heirloom_bib", "a messy dinner", 7)
	busy.advance_generation()
	return busy


func test_round_trip_through_save_text() -> void:
	var busy := _busy_memory()
	var data := HllWorldFixtures.through_save_text(busy.to_dict())
	var other := HllWorldMemory.new()
	assert_str(other.load_dict(data)).is_empty()
	assert_dict(HllWorldFixtures.through_save_text(other.to_dict())).is_equal(data)
	assert_int(other.generation).is_equal(2)
	assert_str(String(other.strongest_memory(&"neighbour_1")["deed"])).is_equal("deed_fence")
	assert_str(String(other.preview_neighbour_id())).is_equal("neighbour_2")


func test_default_section_loads() -> void:
	assert_str(memory.load_dict(HllWorldMemory.default_dict())).is_empty()
	assert_dict(memory.to_dict()).is_equal(HllWorldMemory.default_dict())


func test_inconsistent_saves_are_refused() -> void:
	var good := HllWorldFixtures.through_save_text(_busy_memory().to_dict())
	var cases: Array[Dictionary] = []
	var wrong_id := good.duplicate(true)
	wrong_id["neighbours"]["neighbour_5"] = wrong_id["neighbours"]["neighbour_1"]
	cases.append(wrong_id)
	var odd_repair := good.duplicate(true)
	odd_repair["marks"][0]["repair_style"] = ""
	cases.append(odd_repair)
	var twice := good.duplicate(true)
	twice["heirlooms"].append(twice["heirlooms"][0].duplicate())
	cases.append(twice)
	var bad_weight := good.duplicate(true)
	bad_weight["neighbours"]["neighbour_1"]["memories"][0]["weight"] = 99
	cases.append(bad_weight)
	var bad_name := good.duplicate(true)
	bad_name["neighbours"]["Neighbour One"] = bad_name["neighbours"]["neighbour_1"]
	cases.append(bad_name)
	var survivor := _busy_memory()
	var before := survivor.to_dict()
	for data in cases:
		assert_str(survivor.load_dict(data)).is_not_empty()
		assert_dict(survivor.to_dict()).is_equal(before)


func test_random_damage_never_loads_a_broken_state() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var good := HllWorldFixtures.through_save_text(_busy_memory().to_dict())
	for i in HllFuzz.env_iterations(ITERATIONS):
		var data: Variant = HllFuzz.mutate_variant(rng, good, 0.2)
		if i % 5 == 0:
			data = HllFuzz.random_variant(rng)
		var target := HllWorldMemory.new()
		var problem := target.load_dict(data)
		if problem.is_empty():
			assert_str(HllSchema.validate(target.to_dict(), HllWorldMemory.schema())).is_empty()
			var advanced := target.advance_generation()
			(
				assert_bool(
					advanced.is_empty() or target.generation == HllWorldMemory.MAX_GENERATION
				)
				. is_true()
			)
		else:
			assert_dict(target.to_dict()).is_equal(HllWorldMemory.default_dict())


func test_seeded_play_keeps_every_invariant() -> void:
	for seed_value in range(1, 21):
		var rng := HllTestRng.new(seed_value)
		var play := HllWorldMemory.new()
		for step in 200:
			match rng.int_in(0, 5):
				0:
					play.add_neighbour(
						play.preview_neighbour_id(), "Name %d" % rng.int_in(0, 80), &"t", step
					)
				1:
					var ids := play.neighbours.keys()
					if not ids.is_empty():
						play.remember(rng.pick(ids), &"deed_x", rng.int_in(-12, 12), step)
				2:
					play.house.add_mark(&"house_mark_a", &"hall", "x", step)
				3:
					play.house.repair(
						rng.int_in(-1, play.house.marks.size()), &"house_repair_tape", step
					)
				4:
					play.house.add_heirloom(
						StringName("heirloom_%d" % rng.int_in(0, 70)), "x", step
					)
				_:
					if rng.chance(0.1):
						play.advance_generation()
		(
			assert_str(play.validate_dict(HllWorldFixtures.through_save_text(play.to_dict())))
			. is_empty()
		)
		for id: StringName in play.neighbours:
			assert_int(play.neighbours[id]["memories"].size()).is_less_equal(
				HllWorldMemory.MAX_MEMORIES
			)
			assert_int(absi(play.neighbours[id]["opinion"] as int)).is_less_equal(
				HllWorldMemory.MAX_OPINION
			)
