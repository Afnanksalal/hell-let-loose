extends GdUnitTestSuite
## The item campaign section: schema, default, round trip, checker, fuzzing and the
## generation handoff where only cosmetics carry (D146, D147).

const SEED: int = 8201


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


func test_default_section_is_valid_and_empty() -> void:
	var raw := HllItemSection.empty_dict()
	assert_str(HllItemSection.problem_with(raw)).is_empty()
	assert_int((raw["items"] as Array).size()).is_equal(0)
	assert_int(raw["generation"]).is_equal(1)
	assert_int(raw["version"]).is_equal(HllItemSection.SAVE_VERSION)


func test_round_trip_keeps_everything() -> void:
	var fixture := _filled()
	var raw := fixture.section.to_dict()
	assert_str(HllItemSection.problem_with(raw, fixture.catalog)).is_empty()
	var json := JSON.stringify(raw)
	var back := HllSaveCodec.revive(JSON.parse_string(json)) as Dictionary
	assert_str(HllItemSection.problem_with(back, fixture.catalog)).is_empty()
	var loaded := HllItemSection.from_dict(back)
	assert_dict(loaded.to_dict()).is_equal(raw)
	assert_bool(loaded.has_name(loaded.items[0].display_name)).is_true()
	assert_bool(loaded.has_claimed("reward:g1_d1_night_battle_a1")).is_true()


func test_a_loaded_section_keeps_generating_without_repeating_names() -> void:
	var fixture := _filled(4)
	var loaded := HllItemSection.from_dict(fixture.section.to_dict())
	var again := HllItemFixture.make(4)
	again.section = loaded
	again.novelty = HllNovelty.from_dict(fixture.novelty.to_dict())
	again.generator = HllItemGenerator.new(again.catalog, again.unlocks, again.novelty)
	var before := loaded.names.size()
	again.roll(&"gear", 3, 30)
	assert_int(loaded.names.size()).is_equal(before + 30)
	assert_int(loaded.names.size()).is_equal(
		HllItemSection.from_dict(loaded.to_dict()).names.size()
	)


func test_the_checker_names_each_kind_of_damage() -> void:
	var fixture := _filled()
	var good := fixture.section.to_dict()
	var cases: Array = [
		["items", func(r: Dictionary) -> void: r["items"][0]["base"] = "no_such_base"],
		["items", func(r: Dictionary) -> void: r["items"][0]["rarity"] = "no_such_rarity"],
		["items", func(r: Dictionary) -> void: r["items"][0]["affixes"] = ["no_such_affix"]],
		["items", func(r: Dictionary) -> void: r["items"][1]["uid"] = r["items"][0]["uid"]],
		["items", func(r: Dictionary) -> void: r["items"][0]["kind"] = "pie"],
		[
			"items",
			func(r: Dictionary) -> void: r["items"][0]["name"] = "A Name The Save Does Not List"
		],
		["items", func(r: Dictionary) -> void: r["items"][0]["generation"] = 5],
		["items", func(r: Dictionary) -> void: r["serial"] = 0],
		["items", func(r: Dictionary) -> void: r["items"][0]["heirloom"] = 1],
		["ingredients", func(r: Dictionary) -> void: r["ingredients"]["no_such"] = 1],
		["ingredients", func(r: Dictionary) -> void: r["ingredients"]["sock"] = 100000],
		["recipes", func(r: Dictionary) -> void: r["recipes"] = ["r_nothing"]],
		["recipes", func(r: Dictionary) -> void: r["recipes"] = ["r_sock_sling", "r_sock_sling"]],
		["claim", func(r: Dictionary) -> void: r["claimed"] = ["a", "a"]],
		["names", func(r: Dictionary) -> void: r["names"].append(r["names"][0])],
		["names", func(r: Dictionary) -> void: r["names"][0] = String(r["names"][0]).to_upper()],
		["shape", func(r: Dictionary) -> void: r.erase("seed")],
		["shape", func(r: Dictionary) -> void: r["extra"] = 1],
		["shape", func(r: Dictionary) -> void: r["generation"] = 0],
		["shape", func(r: Dictionary) -> void: r["seed"] = -4],
	]
	for entry in cases:
		var raw := good.duplicate(true)
		(entry[1] as Callable).call(raw)
		(
			assert_str(HllItemSection.problem_with(raw, fixture.catalog))
			. override_failure_message("a damaged section passed: %s" % entry[0])
			. is_not_empty()
		)


func test_the_checker_refuses_oversized_sections() -> void:
	var fixture := _filled()
	var raw := fixture.section.to_dict()
	var limit := fixture.catalog.tables.limit("max_items")
	var items: Array = raw["items"]
	while items.size() <= limit:
		var clone: Dictionary = (items[0] as Dictionary).duplicate(true)
		clone["uid"] = "g1i%d" % (900 + items.size())
		items.append(clone)
	assert_str(HllItemSection.problem_with(raw, fixture.catalog)).is_not_empty()


func test_add_item_is_atomic() -> void:
	var fixture := HllItemFixture.make(5)
	var made := fixture.generator.generate(1, HllItemSpec.make(&"gear", 2, 1, "crate:1"), {})
	assert_bool(fixture.section.add_item(made)).is_true()
	var twin := made.duplicate_item()
	var broken := fixture.generator.generate(
		2, HllItemSpec.make(&"gear", 2, 1, "crate:2"), fixture.section.taken_names()
	)
	broken.origin = ""
	var before := fixture.section.to_dict()
	assert_bool(fixture.section.add_item(twin)).is_false()
	assert_bool(fixture.section.add_item(broken)).is_false()
	assert_dict(fixture.section.to_dict()).is_equal(before)


func test_removing_an_item_keeps_its_name_used() -> void:
	var fixture := _filled()
	var gone := fixture.section.remove_item(fixture.section.items[0].uid)
	assert_object(gone).is_not_null()
	assert_bool(fixture.section.has_name(gone.display_name)).is_true()
	assert_object(fixture.section.remove_item("g1i9999")).is_null()


func test_ingredients_stack_under_the_cap_and_take_atomically() -> void:
	var section := HllItemSection.new()
	var cap := section.tables.limit("max_stack")
	assert_int(section.add_ingredient(&"sock", cap + 50)).is_equal(cap)
	assert_int(section.add_ingredient(&"sock", 1)).is_equal(0)
	assert_int(section.add_ingredient(&"sock", -3)).is_equal(0)
	assert_bool(section.take_ingredients({&"sock": 5, &"kazoo": 1})).is_false()
	assert_int(section.ingredient_count(&"sock")).is_equal(cap)
	assert_bool(section.take_ingredients({&"sock": cap})).is_true()
	assert_bool(section.ingredients.has(&"sock")).is_false()


func test_name_list_stays_inside_its_cap() -> void:
	var section := HllItemSection.new()
	var cap := section.tables.limit("max_names")
	for i in cap + 20:
		section._record_name("name %d" % i)
	assert_int(section.names.size()).is_equal(cap)
	assert_bool(section.has_name("name %d" % (cap + 19))).is_true()
	assert_bool(section.has_name("name 0")).is_false()


func test_fuzzed_sections_are_refused_or_load_back_unchanged() -> void:
	var fixture := _filled()
	var good := fixture.section.to_dict()
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var accepted := 0
	for i in HllFuzz.env_iterations(300):
		var mutated: Variant = HllFuzz.mutate_variant(rng, good.duplicate(true), 0.05)
		if not mutated is Dictionary:
			continue
		var raw: Dictionary = mutated
		var problem := HllItemSection.problem_with(raw, fixture.catalog)
		if problem.is_empty():
			accepted += 1
			var loaded := HllItemSection.from_dict(raw)
			assert_str(HllItemSection.problem_with(loaded.to_dict(), fixture.catalog)).is_empty()
	assert_int(accepted).is_less_equal(HllFuzz.env_iterations(300))


func test_random_json_and_hostile_values_never_pass() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED + 1))
	for i in HllFuzz.env_iterations(200):
		var junk: Variant = HllFuzz.random_variant(rng)
		if junk is Dictionary:
			assert_str(HllItemSection.problem_with(junk as Dictionary)).is_not_empty()
