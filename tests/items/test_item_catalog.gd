extends GdUnitTestSuite
## The shipped item catalogue: size, stage limits, unlock gates, recipes and localization.


func test_shipped_catalogue_has_no_problems() -> void:
	assert_array(HllItemCatalog.load_default().problems).is_empty()


func test_shipped_tables_have_no_problems() -> void:
	assert_array(HllItemTables.load_default().problems).is_empty()


func test_catalogue_meets_the_content_floor() -> void:
	var catalog := HllItemCatalog.shared()
	assert_int(catalog.count_of(HllItemContent.KIND_GEAR)).is_greater_equal(40)
	assert_int(catalog.count_of(HllItemContent.KIND_SKILL)).is_greater_equal(40)
	assert_int(catalog.count_of(HllItemContent.KIND_COSMETIC)).is_greater_equal(60)
	assert_int(catalog.count_of(HllItemContent.KIND_AFFIX)).is_greater_equal(50)
	assert_int(catalog.rarities().size()).is_equal(5)


func test_every_stage_has_content_of_every_kind() -> void:
	var catalog := HllItemCatalog.shared()
	var open := HllItemUnlocks.new()
	for stage in HllItemStage.COUNT:
		for registry_kind: StringName in [
			HllItemContent.KIND_GEAR, HllItemContent.KIND_SKILL, HllItemContent.KIND_COSMETIC
		]:
			var parts := catalog.eligible(registry_kind, stage, open)
			assert_int(parts.size()).is_greater_equal(HllItemCatalog.MIN_PER_STAGE)
			for entry in parts:
				assert_bool(entry.available_at(stage)).is_true()
				assert_str(String(entry.unlock_id)).is_empty()


func test_unlock_gates_hide_parts_until_granted() -> void:
	var catalog := HllItemCatalog.shared()
	var closed := HllItemUnlocks.new()
	var open := HllItemUnlocks.new()
	for id in catalog.unlock_ids():
		open.grant(id, "test")
	var gated := 0
	for stage in HllItemStage.COUNT:
		var before := catalog.eligible(HllItemContent.KIND_GEAR, stage, closed).size()
		var after := catalog.eligible(HllItemContent.KIND_GEAR, stage, open).size()
		assert_int(after).is_greater_equal(before)
		gated += after - before
	assert_int(gated).is_greater(5)


func test_parts_respect_stage_limits() -> void:
	var catalog := HllItemCatalog.shared()
	var baby := catalog.eligible(HllItemContent.KIND_GEAR, HllItemStage.BABY, HllItemUnlocks.new())
	var adult := catalog.eligible(
		HllItemContent.KIND_GEAR, HllItemStage.ADULT, HllItemUnlocks.new()
	)
	for entry in baby:
		assert_int(entry.min_stage).is_equal(0)
	(
		assert_array(baby.map(func(p: HllItemPart) -> StringName: return p.id))
		. contains([&"squeaky_mallet"])
	)
	(
		assert_array(adult.map(func(p: HllItemPart) -> StringName: return p.id))
		. not_contains([&"squeaky_mallet"])
	)


func test_every_recipe_has_a_unique_key_and_a_reachable_stage() -> void:
	var catalog := HllItemCatalog.shared()
	var keys: Dictionary = {}
	for recipe in catalog.recipes():
		assert_bool(keys.has(recipe.key())).is_false()
		keys[recipe.key()] = true
		assert_object(catalog.recipe_for(recipe.verb, Array(recipe.inputs).duplicate())).is_same(
			recipe
		)
	assert_int(keys.size()).is_greater_equal(40)


func test_recipe_lookup_ignores_ingredient_order() -> void:
	var catalog := HllItemCatalog.shared()
	var recipe := catalog.recipe_for(&"tie", [&"sock", &"rubber_band"])
	assert_object(recipe).is_not_null()
	assert_object(catalog.recipe_for(&"tie", [&"rubber_band", &"sock"])).is_same(recipe)
	assert_object(catalog.recipe_for(&"mash", [&"sock", &"rubber_band"])).is_null()


func test_shop_cosmetics_fit_the_personal_progress_table() -> void:
	var shop := HllItemCatalog.shared().shop_cosmetics()
	assert_int(shop.size()).is_between(10, HllItemShop.MAX_SHOP)
	var data := HllProgressData.load_default()
	assert_array(data.problems).is_empty()
	for id: StringName in shop:
		assert_bool(data.has_cosmetic(id)).is_true()
		assert_int(data.cosmetic_cost(id)).is_equal(int(shop[id]))
	assert_bool(data.has_cosmetic(&"hat_party")).is_true()


func test_content_and_locale_agree() -> void:
	assert_array(HllContent.check()).is_empty()


## A registry of copies, so a test can damage a part without changing the cached resource
## every other test reads.
func _copied_registry() -> HllRegistry:
	var source := HllItemContent.load_registry()
	var copy := HllRegistry.new()
	HllItemContent.declare_into(copy)
	for kind: StringName in HllItemContent.KINDS:
		for id in source.ids(kind):
			copy.add(kind, source.get_resource(kind, id).duplicate())
	return copy


func test_a_broken_catalogue_reports_problems() -> void:
	var registry := _copied_registry()
	var gear := registry.get_resource(HllItemContent.KIND_GEAR, &"squeaky_mallet") as HllGearBase
	gear.min_stage = 4
	gear.max_stage = 1
	gear.slot = &"elbow"
	var catalog := HllItemCatalog.from_registry(registry)
	assert_bool(catalog.is_valid()).is_false()
	(
		assert_array(
			catalog.problems.filter(func(p: String) -> bool: return p.contains("squeaky_mallet"))
		)
		. is_not_empty()
	)


func test_a_recipe_with_an_unknown_ingredient_is_reported() -> void:
	var registry := _copied_registry()
	var recipe := registry.get_resource(HllItemContent.KIND_RECIPE, &"r_sock_sling") as HllRecipe
	recipe.inputs = PackedStringArray(["sock", "no_such_thing"])
	var catalog := HllItemCatalog.from_registry(registry)
	(
		assert_array(
			catalog.problems.filter(func(p: String) -> bool: return p.contains("no_such_thing"))
		)
		. is_not_empty()
	)


func test_every_part_has_funny_text_that_is_not_a_placeholder() -> void:
	var catalog := HllItemCatalog.shared()
	for registry_kind: StringName in HllItemContent.KINDS:
		for entry in catalog.parts_of(registry_kind):
			assert_int(entry.display_name.length()).is_greater(2)
			assert_int(entry.flavor.length()).is_greater(12)
			assert_bool(entry.flavor.to_lower().contains("todo")).is_false()
