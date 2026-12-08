extends GdUnitTestSuite
## The generation handoff of the item section: only cosmetics carry, as heirlooms (D146).

const SEED: int = 8211


func _filled(seed_value: int = 3) -> HllItemFixture:
	var fixture := HllItemFixture.make(seed_value)
	fixture.stock(2)
	fixture.roll(&"gear", 3, 6)
	fixture.roll(&"skill", 3, 4)
	fixture.roll(&"cosmetic", 3, 10)
	fixture.section.learn_recipe(&"r_sock_sling")
	fixture.section.claim("reward:g1_d1_night_battle_a1")
	fixture.section.tried["mash|kazoo,sock"] = 2
	return fixture


func test_only_cosmetics_carry_to_the_next_generation() -> void:
	var fixture := _filled()
	var next := fixture.section.next_generation()
	assert_int(next.generation).is_equal(2)
	assert_int(next.items.size()).is_greater(0)
	for entry in next.items:
		assert_str(String(entry.kind)).is_equal("cosmetic")
		assert_bool(entry.is_heirloom()).is_true()
		assert_int(entry.heirloom).is_equal(1)
		assert_int(entry.generation).is_equal(1)
		assert_int(entry.carried).is_equal(1)
	assert_int(next.items_of_kind(&"gear").size()).is_equal(0)
	assert_int(next.items_of_kind(&"skill").size()).is_equal(0)
	assert_dict(next.ingredients).is_empty()
	assert_array(next.recipes).is_empty()
	assert_array(next.claimed).is_empty()
	assert_dict(next.tried).is_empty()
	assert_int(next.crafts).is_equal(0)
	assert_int(next.serial).is_equal(0)
	assert_str(HllItemSection.problem_with(next.to_dict(), fixture.catalog)).is_empty()


func test_next_generation_does_not_change_the_old_section() -> void:
	var fixture := _filled()
	var before := fixture.section.to_dict()
	fixture.section.next_generation()
	assert_dict(fixture.section.to_dict()).is_equal(before)


func test_next_generation_is_deterministic_and_idempotent() -> void:
	var fixture := _filled()
	var a := fixture.section.next_generation().to_dict()
	var b := fixture.section.next_generation().to_dict()
	assert_dict(a).is_equal(b)


func test_heirlooms_keep_the_first_generation_through_many_changes() -> void:
	var fixture := _filled()
	var section := fixture.section
	for generation in range(2, 6):
		section = section.next_generation()
		assert_int(section.generation).is_equal(generation)
		assert_str(HllItemSection.problem_with(section.to_dict(), fixture.catalog)).is_empty()
	for entry in section.items:
		assert_int(entry.heirloom).is_equal(1)
		assert_int(entry.carried).is_equal(4)


func test_new_items_in_the_next_generation_never_clash_with_heirlooms() -> void:
	var fixture := _filled()
	var next := fixture.section.next_generation()
	var again := HllItemFixture.make(3)
	again.section = next
	again.novelty = HllNovelty.from_dict(fixture.novelty.to_dict())
	again.generator = HllItemGenerator.new(again.catalog, again.unlocks, again.novelty)
	var heir_uids := next.items.map(func(e: HllGeneratedItem) -> String: return e.uid)
	var fresh := again.roll(&"cosmetic", 3, 12)
	for entry in fresh:
		assert_array(heir_uids).not_contains([entry.uid])
		assert_str(entry.uid).starts_with("g2i")
		assert_bool(entry.is_heirloom()).is_false()
	assert_str(HllItemSection.problem_with(next.to_dict(), fixture.catalog)).is_empty()


func test_names_stay_unique_across_generations() -> void:
	var fixture := _filled()
	var old_names := fixture.section.names.duplicate()
	var next := fixture.section.next_generation()
	for text in old_names:
		assert_bool(next.has_name(text)).is_true()
	var again := HllItemFixture.make(3)
	again.section = next
	again.novelty = HllNovelty.from_dict(fixture.novelty.to_dict())
	again.generator = HllItemGenerator.new(again.catalog, again.unlocks, again.novelty)
	for entry in again.roll(&"gear", 3, 40):
		assert_array(old_names).not_contains([entry.display_name.to_lower()])


func test_the_carry_is_capped_and_can_be_chosen() -> void:
	var fixture := HllItemFixture.make(6)
	var cap := fixture.catalog.tables.limit("max_heirlooms")
	fixture.roll(&"cosmetic", 3, cap + 10)
	assert_int(fixture.section.next_generation().items.size()).is_equal(cap)
	var chosen: Array[String] = [
		fixture.section.items[0].uid, fixture.section.items[1].uid, "g1i99999"
	]
	var next := fixture.section.next_generation(chosen)
	assert_int(next.items.size()).is_equal(2)


func test_gear_chosen_for_the_carry_is_ignored() -> void:
	var fixture := _filled()
	var gear_uid := fixture.section.items_of_kind(&"gear")[0].uid
	var next := fixture.section.next_generation([gear_uid] as Array[String])
	assert_int(next.items.size()).is_equal(0)


func test_an_empty_section_carries_nothing() -> void:
	var next := HllItemSection.new().next_generation()
	assert_int(next.items.size()).is_equal(0)
	assert_str(HllItemSection.problem_with(next.to_dict())).is_empty()


func test_property_random_play_across_generations_stays_valid() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED + 2))
	for round_index in HllFuzz.env_iterations(8):
		var fixture := HllItemFixture.make(rng.int_in(1, 99999))
		var section := fixture.section
		for generation in rng.int_in(2, 5):
			var gen_fixture := HllItemFixture.make(fixture.section.seed_value)
			gen_fixture.section = section
			gen_fixture.novelty = fixture.novelty
			gen_fixture.generator = HllItemGenerator.new(
				gen_fixture.catalog, gen_fixture.unlocks, gen_fixture.novelty
			)
			gen_fixture.roll(&"cosmetic", rng.int_in(0, 4), rng.int_in(0, 12))
			gen_fixture.roll(&"gear", rng.int_in(0, 4), rng.int_in(0, 8))
			section = section.next_generation()
			var problem := HllItemSection.problem_with(section.to_dict(), fixture.catalog)
			(
				assert_str(problem)
				. override_failure_message("round %d: %s" % [round_index, problem])
				. is_empty()
			)
			for entry in section.items:
				assert_str(String(entry.kind)).is_equal("cosmetic")
