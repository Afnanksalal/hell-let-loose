extends GdUnitTestSuite
## The seeded item generator: determinism, stage and unlock limits, unique names, novelty.

const SEED: int = 7001


func _spec(kind: StringName, stage: int) -> HllItemSpec:
	return HllItemSpec.make(kind, stage, 1, "crate:1")


func test_same_seed_and_history_give_the_same_item() -> void:
	for kind in HllItemCatalog.item_kinds():
		var first := HllItemFixture.make(5)
		var second := HllItemFixture.make(5)
		var a := first.generator.generate(99, _spec(kind, 2), {})
		var b := second.generator.generate(99, _spec(kind, 2), {})
		assert_dict(a.to_dict()).is_equal(b.to_dict())


func test_different_seeds_give_different_items() -> void:
	var names: Dictionary = {}
	for i in 40:
		var fixture := HllItemFixture.make(1)
		names[fixture.generator.generate(i * 7919 + 3, _spec(&"gear", 3), {}).display_name] = true
	assert_int(names.size()).is_greater(30)


func test_an_item_only_uses_parts_of_its_stage() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	for stage in HllItemStage.COUNT:
		var fixture := HllItemFixture.make(3)
		for i in HllFuzz.env_iterations(30):
			var kind: StringName = rng.pick(HllItemCatalog.item_kinds())
			var made := fixture.generator.generate(
				rng.int_in(0, 1000000), _spec(kind, stage), fixture.section.taken_names()
			)
			assert_object(made).is_not_null()
			var base := fixture.catalog.item_part(kind, made.base)
			assert_bool(base.available_at(stage)).is_true()
			var tier := fixture.catalog.rarity(made.rarity)
			assert_bool(tier.available_at(stage)).is_true()
			for id in made.affixes:
				var affix := fixture.catalog.part(HllItemContent.KIND_AFFIX, id) as HllAffix
				assert_bool(affix.available_at(stage)).is_true()
				assert_bool(affix.min_rarity <= tier.rank).is_true()
				assert_bool(affix.applies_to.has(String(kind))).is_true()
			fixture.section.add_item(made)


func test_babies_never_roll_the_top_rarities() -> void:
	var fixture := HllItemFixture.make(2)
	for i in 120:
		var made := fixture.generator.generate(
			i + 1, _spec(&"gear", 0), fixture.section.taken_names()
		)
		assert_int(fixture.catalog.rarity(made.rarity).rank).is_less_equal(1)
		fixture.section.add_item(made)


func test_locked_parts_never_appear_until_unlocked() -> void:
	var fixture := HllItemFixture.make(4, false)
	for i in 80:
		var made := fixture.generator.generate(
			i + 1, _spec(&"gear", 1), fixture.section.taken_names()
		)
		var base := fixture.catalog.item_part(&"gear", made.base)
		assert_str(String(base.unlock_id)).is_empty()
		fixture.section.add_item(made)
	assert_bool(fixture.unlocks.grant(&"room_kitchen", "test")).is_true()
	var seen_kitchen := false
	for i in 400:
		var made := fixture.generator.generate(
			i + 1000, _spec(&"gear", 1), fixture.section.taken_names()
		)
		seen_kitchen = seen_kitchen or made.base == &"sippy_bazooka"
		fixture.section.add_item(made)
	assert_bool(seen_kitchen).is_true()


func test_a_forced_base_is_used_and_a_locked_one_is_refused() -> void:
	var fixture := HllItemFixture.make(4, false)
	var spec := _spec(&"gear", 1)
	spec.forced_base = &"sock_sling"
	assert_str(String(fixture.generator.generate(5, spec, {}).base)).is_equal("sock_sling")
	spec.forced_base = &"sippy_bazooka"
	assert_object(fixture.generator.generate(5, spec, {})).is_null()
	spec.forced_base = &"squeaky_mallet"
	spec.stage = 4
	assert_object(fixture.generator.generate(5, spec, {})).is_null()


func test_bad_specs_make_nothing() -> void:
	var fixture := HllItemFixture.make()
	assert_object(fixture.generator.generate(1, _spec(&"pie", 1), {})).is_null()
	assert_object(fixture.generator.generate(1, _spec(&"gear", 9), {})).is_null()
	assert_object(fixture.generator.generate(1, _spec(&"gear", -1), {})).is_null()


func test_min_rarity_raises_the_floor() -> void:
	var fixture := HllItemFixture.make(6)
	var spec := _spec(&"gear", 3)
	spec.min_rarity = 2
	for i in 40:
		var made := fixture.generator.generate(i + 1, spec, fixture.section.taken_names())
		assert_int(fixture.catalog.rarity(made.rarity).rank).is_greater_equal(2)
		fixture.section.add_item(made)


func test_affix_groups_never_repeat_inside_one_item() -> void:
	var fixture := HllItemFixture.make(8)
	for i in 200:
		var made := fixture.generator.generate(
			i + 1, _spec(&"gear", 4), fixture.section.taken_names()
		)
		var groups: Dictionary = {}
		var prefixes := 0
		var suffixes := 0
		for id in made.affixes:
			var affix := fixture.catalog.part(HllItemContent.KIND_AFFIX, id) as HllAffix
			assert_bool(groups.has(affix.group)).is_false()
			groups[affix.group] = true
			if affix.position == HllAffix.PREFIX:
				prefixes += 1
			else:
				suffixes += 1
		assert_int(prefixes).is_less_equal(HllItemGenerator.MAX_PREFIXES)
		assert_int(suffixes).is_less_equal(HllItemGenerator.MAX_SUFFIXES)
		fixture.section.add_item(made)


func test_generated_items_fit_the_item_schema() -> void:
	var fixture := HllItemFixture.make(9)
	var all := fixture.roll(&"gear", 4, 40)
	all.append_array(fixture.roll(&"skill", 3, 40))
	all.append_array(fixture.roll(&"cosmetic", 2, 40))
	assert_int(all.size()).is_equal(120)
	for made in all:
		assert_str(HllSchema.validate(made.to_dict(), HllGeneratedItem.schema())).is_empty()
		assert_int(made.power).is_greater_equal(1)
		assert_bool(made.display_name.contains("{")).is_false()
		assert_bool(made.flavor.contains("{")).is_false()


func test_names_are_unique_within_a_save() -> void:
	var fixture := HllItemFixture.make(11)
	var seen: Dictionary = {}
	for made in fixture.roll(&"gear", 4, 200):
		assert_bool(seen.has(made.display_name.to_lower())).is_false()
		seen[made.display_name.to_lower()] = true
	assert_int(seen.size()).is_equal(200)


func test_a_taken_name_gets_a_numbered_variant() -> void:
	var fixture := HllItemFixture.make(12)
	var base := fixture.generator.generate(77, _spec(&"gear", 0), {})
	var taken: Dictionary = {}
	taken[base.display_name.to_lower()] = true
	var again := fixture.generator.generate(77, _spec(&"gear", 0), taken)
	assert_bool(taken.has(again.display_name.to_lower())).is_false()
	var naming := HllItemNaming.new(fixture.catalog.tables, fixture.novelty)
	var rng := HllBattleRng.from_seed(1)
	var forced := naming.build_name(rng, "Squeaky Mallet", [], [], 0, {"squeaky mallet": true})
	assert_str(forced["name"]).is_not_equal("Squeaky Mallet")


func test_name_numbering_never_collides_when_everything_is_taken() -> void:
	var fixture := HllItemFixture.make(13)
	var naming := HllItemNaming.new(fixture.catalog.tables, fixture.novelty)
	var taken: Dictionary = {"squeaky mallet": true}
	for i in 30:
		var made := naming.build_name(HllBattleRng.from_seed(i), "Squeaky Mallet", [], [], 0, taken)
		var lower := (made["name"] as String).to_lower()
		assert_bool(taken.has(lower)).is_false()
		taken[lower] = true


func test_flavor_is_bounded_and_ends_with_a_filled_line() -> void:
	var fixture := HllItemFixture.make(14)
	for made in fixture.roll(&"cosmetic", 4, 60):
		assert_int(made.flavor.length()).is_between(20, HllGeneratedItem.MAX_FLAVOR)
		assert_bool(made.flavor.contains("{")).is_false()


func test_novelty_prefers_fresh_parts() -> void:
	# With the history on, fewer repeats of one base than with an empty history each time.
	var fresh := HllItemFixture.make(15)
	var bases: Dictionary = {}
	for made in fresh.roll(&"gear", 2, 60):
		bases[made.base] = int(bases.get(made.base, 0)) + 1
	var distinct_with_history := bases.size()
	var stale := HllItemFixture.make(15)
	var stale_bases: Dictionary = {}
	for i in 60:
		var blank := HllItemNovelty.new({})
		var generator := HllItemGenerator.new(stale.catalog, stale.unlocks, blank)
		var made := generator.generate(HllItemSeed.derive(15, "x:%d" % i), _spec(&"gear", 2), {})
		stale_bases[made.base] = int(stale_bases.get(made.base, 0)) + 1
	assert_int(distinct_with_history).is_greater_equal(stale_bases.size())


func test_one_hundred_items_have_no_repeated_name_or_flavor() -> void:
	var fixture := HllItemFixture.make(16)
	var names: Dictionary = {}
	var flavors: Dictionary = {}
	for made in fixture.roll(&"gear", 4, 100):
		names[made.display_name] = true
		flavors[made.flavor] = true
	assert_int(names.size()).is_equal(100)
	assert_int(flavors.size()).is_greater_equal(95)


func test_generating_does_not_touch_global_random_state() -> void:
	seed(123)
	var before := randi()
	seed(123)
	var fixture := HllItemFixture.make(17)
	fixture.roll(&"skill", 3, 20)
	assert_int(randi()).is_equal(before)


func test_freshness_falls_as_parts_repeat() -> void:
	var fixture := HllItemFixture.make(18)
	var made := fixture.roll(&"gear", 1, 1)[0]
	var after_one := fixture.generator.freshness(made)
	for i in 5:
		fixture.novelty.mark(StringName("base_gear"), String(made.base))
	assert_float(fixture.generator.freshness(made)).is_less(after_one)


func test_property_every_seeded_item_validates_against_the_section_checker() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED + 1))
	for round_index in HllFuzz.env_iterations(12):
		var fixture := HllItemFixture.make(rng.int_in(1, 100000))
		var stage := rng.int_in(0, 4)
		for kind in HllItemCatalog.item_kinds():
			fixture.roll(kind, stage, rng.int_in(1, 12))
		var problem := HllItemSection.problem_with(fixture.section.to_dict(), fixture.catalog)
		(
			assert_str(problem)
			. override_failure_message("round %d: %s" % [round_index, problem])
			. is_empty()
		)
