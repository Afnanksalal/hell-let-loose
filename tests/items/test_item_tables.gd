extends GdUnitTestSuite
## The rule tables and the small helpers: stage names, seeds and bad-data handling.


func _read(path: String) -> Dictionary:
	var json := JSON.new()
	assert_int(json.parse(FileAccess.get_file_as_string(path))).is_equal(OK)
	return HllSaveCodec.revive(json.data) as Dictionary


func _crafting() -> Dictionary:
	return _read(HllItemTables.CRAFTING_PATH)


func _naming() -> Dictionary:
	return _read(HllItemTables.NAMING_PATH)


func test_stage_names_map_to_aging_stage_names() -> void:
	assert_int(HllItemStage.rank_of(&"toddler")).is_equal(1)
	assert_int(HllItemStage.rank_of(&"giant")).is_equal(-1)
	assert_str(String(HllItemStage.id_of(4))).is_equal("adult")
	assert_str(String(HllItemStage.id_of(5))).is_empty()
	assert_int(HllItemStage.from_aging(&"baby")).is_equal(0)
	assert_int(HllItemStage.from_aging(&"infancy")).is_equal(0)
	assert_int(HllItemStage.from_aging(&"adulthood")).is_equal(4)
	assert_int(HllItemStage.from_aging(&"retirement")).is_equal(-1)
	assert_bool(HllItemStage.is_valid(-1)).is_false()


func test_stage_map_covers_every_aging_stage_in_the_data() -> void:
	var raw := _read("res://game/data/aging/stages.json")
	for entry: Dictionary in raw["stages"]:
		assert_int(HllItemStage.from_aging(StringName(entry["id"] as String))).is_greater_equal(0)


func test_seed_derivation_is_stable_and_label_sensitive() -> void:
	assert_int(HllItemSeed.derive(1, "craft:1")).is_equal(HllItemSeed.derive(1, "craft:1"))
	assert_int(HllItemSeed.derive(1, "craft:1")).is_not_equal(HllItemSeed.derive(1, "craft:2"))
	assert_int(HllItemSeed.derive(1, "craft:1")).is_not_equal(HllItemSeed.derive(2, "craft:1"))
	assert_int(HllItemSeed.derive(1, "craft:1")).is_between(0, 0xFFFFFFFF)
	assert_int(HllItemSeed.derive(-5, "")).is_between(0, 0xFFFFFFFF)


func test_pick_follows_the_weights_and_handles_empty_lists() -> void:
	var rng := HllBattleRng.from_seed(3)
	assert_int(HllItemSeed.pick(rng, [] as Array[float])).is_equal(-1)
	var counts := [0, 0, 0]
	for i in 3000:
		counts[HllItemSeed.pick(rng, [1.0, 0.0, 3.0] as Array[float])] += 1
	assert_int(counts[1]).is_equal(0)
	assert_int(counts[2]).is_greater(counts[0] * 2)
	assert_int(HllItemSeed.pick(rng, [0.0, 0.0] as Array[float])).is_between(0, 1)


func test_tables_expose_their_content() -> void:
	var tables := HllItemTables.shared()
	assert_int(tables.verb_ids().size()).is_greater_equal(8)
	assert_str(String(tables.verb(&"mash")["name"])).is_equal("Mash")
	assert_dict(tables.verb(&"nope")).is_empty()
	assert_int(int(tables.drop_for(&"won")["ingredients"])).is_equal(3)
	assert_dict(tables.drop_for(&"nope")).is_empty()
	assert_int(tables.limit("max_items")).is_greater(0)
	assert_int(tables.limit("nope")).is_equal(0)
	assert_int(tables.strings("dud_results").size()).is_greater_equal(10)
	assert_int(tables.templates().size()).is_greater_equal(10)
	assert_dict(tables.crate_cost()).contains_key_value(&"toy_parts", 4)


func test_text_keys_are_stable_and_complete() -> void:
	var texts := HllItemTables.shared().texts()
	assert_bool(texts.has("item.titles.0")).is_true()
	assert_bool(texts.has("item.verb.mash.name")).is_true()
	assert_bool(texts.has("item.templates.0")).is_false()
	assert_int(texts.size()).is_greater(100)


func test_bad_table_data_is_reported() -> void:
	var crafting := _crafting()
	var naming := _naming()
	var cases: Array = [
		func(c: Dictionary, _n: Dictionary) -> void: c["limits"]["max_items"] = 0,
		func(c: Dictionary, _n: Dictionary) -> void: c["crate"]["cost"] = {},
		func(c: Dictionary, _n: Dictionary) -> void: c["crate"]["kinds"] = {"pie": 3},
		func(c: Dictionary, _n: Dictionary) -> void: c["hint_after"] = 0,
		func(c: Dictionary, _n: Dictionary) -> void: c["verbs"]["mash"]["min_inputs"] = 5,
		func(c: Dictionary, _n: Dictionary) -> void: c["verbs"]["mash"]["min_stage"] = 9,
		func(c: Dictionary, _n: Dictionary) -> void: c["drops"]["won"]["item_pct"] = 400,
		func(c: Dictionary, _n: Dictionary) -> void: c["hints"] = ["{nope}"],
		func(c: Dictionary, _n: Dictionary) -> void: c.erase("dud"),
		func(_c: Dictionary, n: Dictionary) -> void: n["templates"][0]["text"] = "no base here",
		func(_c: Dictionary, n: Dictionary) -> void:
			n["templates"][1]["text"] = "{pre} {base} {oops}",
		func(_c: Dictionary, n: Dictionary) -> void: n["templates"][1]["needs"] = [],
		func(_c: Dictionary, n: Dictionary) -> void:
			n["templates"] = [
				{"text": "{pre} {base}", "needs": ["pre"], "min_rarity": 0, "max_rarity": 4}
			],
		func(_c: Dictionary, n: Dictionary) -> void: n["closers"] = ["Smells of {mystery}."],
		func(_c: Dictionary, n: Dictionary) -> void: n["titles"] = [],
		func(_c: Dictionary, n: Dictionary) -> void: n["extra"] = 1,
	]
	for entry in cases:
		var c := crafting.duplicate(true)
		var n := naming.duplicate(true)
		(entry as Callable).call(c, n)
		(
			assert_bool(HllItemTables.from_dicts(c, n).is_valid())
			. override_failure_message("bad table data passed")
			. is_false()
		)
	assert_bool(HllItemTables.from_dicts(crafting, naming).is_valid()).is_true()


func test_a_missing_data_file_gives_a_reported_problem_not_a_crash() -> void:
	var tables := HllItemTables.from_dicts({}, {})
	assert_bool(tables.is_valid()).is_false()
	assert_int(tables.limit("max_items")).is_equal(0)
