extends GdUnitTestSuite
## The crafting table: discovery by experiment, the recipe book, duds, hints and refusals.

const SEED: int = 8101


func _craft(
	fixture: HllItemFixture, verb: StringName, ids: Array[StringName], stage: int
) -> HllItemResult:
	return HllItemCrafting.new(fixture.generator).craft(fixture.section, verb, ids, stage)


func _ids(list: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Variant in list:
		out.append(StringName(entry as String))
	return out


func test_a_matching_try_makes_the_result_and_writes_the_recipe() -> void:
	var fixture := HllItemFixture.make(1)
	fixture.stock(3)
	var result := _craft(fixture, &"tie", [&"rubber_band", &"sock"], 1)
	assert_bool(result.ok()).is_true()
	assert_int(result.outcome).is_equal(HllItemResult.Outcome.CRAFTED)
	assert_bool(result.new_recipe).is_true()
	assert_str(String(result.recipe_id)).is_equal("r_sock_sling")
	assert_int(result.items.size()).is_equal(1)
	assert_str(String(result.items[0].base)).is_equal("sock_sling")
	assert_str(result.items[0].origin).is_equal("craft:r_sock_sling")
	assert_int(fixture.section.ingredient_count(&"sock")).is_equal(2)
	assert_int(fixture.section.ingredient_count(&"rubber_band")).is_equal(2)
	assert_bool(fixture.section.knows_recipe(&"r_sock_sling")).is_true()
	assert_bool(fixture.section.has_item(result.items[0].uid)).is_true()


func test_crafted_gear_is_at_least_snazzy() -> void:
	var fixture := HllItemFixture.make(2)
	fixture.stock(5)
	for i in 4:
		var result := _craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
		assert_int(fixture.catalog.rarity(result.items[0].rarity).rank).is_greater_equal(1)


func test_crafting_twice_makes_two_different_items_and_the_recipe_is_new_once() -> void:
	var fixture := HllItemFixture.make(3)
	fixture.stock(4)
	var first := _craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
	var second := _craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
	assert_bool(first.new_recipe).is_true()
	assert_bool(second.new_recipe).is_false()
	assert_str(first.items[0].display_name).is_not_equal(second.items[0].display_name)
	assert_str(first.items[0].uid).is_not_equal(second.items[0].uid)


func test_ingredient_order_does_not_matter() -> void:
	var fixture := HllItemFixture.make(4)
	fixture.stock(2)
	assert_bool(_craft(fixture, &"tie", [&"rubber_band", &"sock"], 1).items.size() == 1).is_true()


func test_a_craft_can_make_an_ingredient_for_later() -> void:
	var fixture := HllItemFixture.make(5)
	for id: StringName in [&"pasta_noodles", &"yarn_ball", &"plastic_bucket"]:
		fixture.section.add_ingredient(id, 1)
	var made := _craft(fixture, &"mash", [&"pasta_noodles", &"yarn_ball"], 0)
	assert_bool(made.ok() and made.outcome == HllItemResult.Outcome.CRAFTED).is_true()
	assert_int(fixture.section.ingredient_count(&"noodle_rope")).is_equal(1)
	assert_int(made.items.size()).is_equal(0)
	var chain := _craft(fixture, &"tie", [&"noodle_rope", &"plastic_bucket"], 2)
	assert_str(String(chain.items[0].base)).is_equal("jump_rope_whip")
	assert_int(fixture.section.ingredient_count(&"noodle_rope")).is_equal(0)


func test_a_miss_costs_nothing_and_is_funny() -> void:
	var fixture := HllItemFixture.make(6)
	fixture.stock(2)
	var before := fixture.section.ingredients.duplicate()
	var result := _craft(fixture, &"mash", [&"sock", &"kazoo"], 1)
	assert_bool(result.ok()).is_true()
	assert_int(result.outcome).is_equal(HllItemResult.Outcome.DUD)
	assert_int(result.text.length()).is_greater(30)
	assert_dict(fixture.section.ingredients).is_equal(before)
	assert_int(fixture.section.items.size()).is_equal(0)
	assert_int(fixture.section.dud_streak).is_equal(1)


func test_the_same_miss_gives_the_same_line_and_is_not_counted_twice() -> void:
	var fixture := HllItemFixture.make(7)
	fixture.stock(2)
	var first := _craft(fixture, &"mash", [&"sock", &"kazoo"], 1)
	var second := _craft(fixture, &"mash", [&"sock", &"kazoo"], 1)
	var third := _craft(fixture, &"mash", [&"kazoo", &"sock"], 1)
	assert_str(second.text).is_equal(third.text)
	assert_str(first.text).is_not_empty()
	assert_int(fixture.section.dud_streak).is_equal(1)
	(
		assert_int(int(fixture.section.tried[HllRecipe.make_key(&"mash", [&"sock", &"kazoo"])]))
		. is_equal(1)
	)


func test_different_misses_give_different_lines() -> void:
	var fixture := HllItemFixture.make(8)
	fixture.stock(2)
	var lines: Dictionary = {}
	var ids: Array[StringName] = [
		&"sock", &"kazoo", &"rubber_duck", &"yarn_ball", &"tape_roll", &"old_shoe"
	]
	for a in ids.size():
		for b in range(a + 1, ids.size()):
			var result := _craft(fixture, &"stack", [ids[a], ids[b]], 4)
			if result.outcome == HllItemResult.Outcome.DUD:
				lines[result.text] = true
	assert_int(lines.size()).is_greater_equal(10)


func test_a_run_of_different_misses_earns_a_hint_toward_a_real_recipe() -> void:
	var fixture := HllItemFixture.make(9)
	fixture.stock(2)
	var hint := ""
	var tries: Array = [
		[&"sock", &"kazoo"],
		[&"sock", &"yarn_ball"],
		[&"kazoo", &"yarn_ball"],
		[&"sock", &"old_shoe"]
	]
	for pair in tries:
		var result := _craft(fixture, &"mash", _ids(pair), 1)
		hint = result.hint if not result.hint.is_empty() else hint
	assert_str(hint).is_not_empty()
	assert_bool(hint.contains("{")).is_false()
	assert_int(fixture.section.dud_streak).is_less(tables(fixture).hint_after())


func tables(fixture: HllItemFixture) -> HllItemTables:
	return fixture.catalog.tables


func test_a_hit_resets_the_streak() -> void:
	var fixture := HllItemFixture.make(10)
	fixture.stock(3)
	_craft(fixture, &"mash", [&"sock", &"kazoo"], 1)
	assert_int(fixture.section.dud_streak).is_equal(1)
	_craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
	assert_int(fixture.section.dud_streak).is_equal(0)


func test_refusals_change_nothing() -> void:
	var fixture := HllItemFixture.make(11)
	fixture.stock(1)
	var before := fixture.section.to_dict()
	var cases: Array = [
		[&"nope", [&"sock", &"kazoo"], 1, HllItemResult.Status.UNKNOWN_VERB],
		[&"mash", [&"sock"], 1, HllItemResult.Status.INVALID],
		[&"mash", [&"sock", &"sock", &"sock", &"sock"], 1, HllItemResult.Status.INVALID],
		[&"mash", [&"sock", &"sock"], 1, HllItemResult.Status.MISSING],
		[&"mash", [&"sock", &"ghost_pepper"], 1, HllItemResult.Status.UNKNOWN_INGREDIENT],
		[&"mash", [&"sock", &"kazoo"], 9, HllItemResult.Status.INVALID],
		[&"tie", [&"sock", &"rubber_band"], 0, HllItemResult.Status.LOCKED],
		[&"mash", [&"sock", &"glitter_jar"], 1, HllItemResult.Status.LOCKED],
	]
	for entry in cases:
		var result := _craft(fixture, entry[0], _ids(entry[1]), entry[2])
		assert_int(result.status).is_equal(entry[3])
		assert_dict(fixture.section.to_dict()).is_equal(before)


func test_a_locked_verb_needs_its_unlock() -> void:
	var fixture := HllItemFixture.make(12, false)
	fixture.section.add_ingredient(&"cardboard_box", 2)
	fixture.section.add_ingredient(&"egg_carton", 2)
	assert_int(_craft(fixture, &"tape", [&"cardboard_box", &"egg_carton"], 2).status).is_equal(
		HllItemResult.Status.LOCKED
	)
	fixture.unlocks.grant(&"room_garage", "test")
	fixture.unlocks.grant(&"room_kitchen", "test")
	assert_int(_craft(fixture, &"tape", [&"cardboard_box", &"egg_carton"], 2).status).is_equal(
		HllItemResult.Status.OK
	)


func test_a_recipe_beyond_the_stage_is_a_dud_that_does_not_leak() -> void:
	var fixture := HllItemFixture.make(13)
	fixture.stock(2)
	var result := _craft(fixture, &"mash", [&"wind_up_key", &"couch_coin"], 1)
	assert_int(result.outcome).is_equal(HllItemResult.Outcome.DUD)
	assert_str(String(result.recipe_id)).is_empty()
	assert_bool(fixture.section.knows_recipe(&"r_mood_ring_charm")).is_false()
	var ready := _craft(fixture, &"mash", [&"wind_up_key", &"couch_coin"], 3)
	assert_int(ready.outcome).is_equal(HllItemResult.Outcome.CRAFTED)


func test_a_full_toy_chest_refuses_before_taking_anything() -> void:
	var fixture := HllItemFixture.make(14)
	fixture.stock(5)
	var limit := fixture.catalog.tables.limit("max_items")
	fixture.roll(&"gear", 4, limit)
	assert_int(fixture.section.items.size()).is_equal(limit)
	var before := fixture.section.ingredients.duplicate()
	var result := _craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
	assert_int(result.status).is_equal(HllItemResult.Status.FULL)
	assert_dict(fixture.section.ingredients).is_equal(before)


func test_recipe_book_shows_known_recipes_and_hides_the_rest() -> void:
	var fixture := HllItemFixture.make(15)
	fixture.stock(3)
	var table := HllItemCrafting.new(fixture.generator)
	var before := table.book_progress(fixture.section, 1)
	assert_int(int(before["known"])).is_equal(0)
	assert_int(int(before["available"])).is_greater(5)
	_craft(fixture, &"tie", [&"sock", &"rubber_band"], 1)
	var book := table.recipe_book(fixture.section, 1)
	var known := book.filter(func(e: Dictionary) -> bool: return e["known"])
	assert_int(known.size()).is_equal(1)
	assert_str(known[0]["result_name"]).is_equal("Sock Sling")
	for entry in book:
		if not entry["known"]:
			assert_int(entry.size()).is_equal(2)
	assert_int(int(table.book_progress(fixture.section, 1)["known"])).is_equal(1)


func test_every_recipe_can_be_discovered_by_trying_it() -> void:
	var fixture := HllItemFixture.make(16)
	var table := HllItemCrafting.new(fixture.generator)
	for recipe in fixture.catalog.recipes():
		var stage := recipe.min_stage
		fixture.section.ingredients.clear()
		for input in recipe.inputs:
			fixture.section.add_ingredient(StringName(input), 1)
		var result := table.craft(fixture.section, recipe.verb, _ids(Array(recipe.inputs)), stage)
		(
			assert_int(result.outcome)
			. override_failure_message("%s failed: %s" % [recipe.id, result.message])
			. is_equal(HllItemResult.Outcome.CRAFTED)
		)
		assert_str(String(result.recipe_id)).is_equal(String(recipe.id))
		if fixture.section.items.size() >= fixture.catalog.tables.limit("max_items") - 1:
			fixture.section.items.clear()


func test_seeded_experiments_never_break_the_section() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var all_ingredients := fixture_ingredient_ids()
	for round_index in HllFuzz.env_iterations(10):
		var fixture := HllItemFixture.make(rng.int_in(1, 99999))
		fixture.stock(3)
		var table := HllItemCrafting.new(fixture.generator)
		var verbs := fixture.catalog.tables.verb_ids()
		for step in 60:
			var picks: Array[StringName] = []
			for i in rng.int_in(1, 4):
				picks.append(rng.pick(all_ingredients))
			var before := fixture.section.to_dict()
			var result := table.craft(fixture.section, rng.pick(verbs), picks, rng.int_in(0, 4))
			if not result.ok():
				assert_dict(fixture.section.to_dict()).is_equal(before)
			var problem := HllItemSection.problem_with(fixture.section.to_dict(), fixture.catalog)
			(
				assert_str(problem)
				. override_failure_message("round %d step %d: %s" % [round_index, step, problem])
				. is_empty()
			)


func fixture_ingredient_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in HllItemCatalog.shared().parts_of(HllItemContent.KIND_INGREDIENT):
		out.append(entry.id)
	return out
