extends GdUnitTestSuite
## The reward model as data: the shipped file is valid, every resource has a use, and bad
## data is named rather than half loaded.


func _raw() -> Dictionary:
	var text := FileAccess.get_file_as_string(HllProgressData.PATH)
	var json := JSON.new()
	assert_int(json.parse(text)).is_equal(OK)
	return HllSaveCodec.revive(json.data) as Dictionary


func _problems_of(raw: Dictionary) -> Array[String]:
	return HllProgressData.from_dict(raw).problems


func test_the_shipped_data_is_valid() -> void:
	var data := HllProgressData.load_default()
	assert_array(data.problems).is_empty()
	assert_bool(data.is_valid()).is_true()


func test_every_resource_has_an_owner_a_cap_a_use_a_source_and_a_sink() -> void:
	var data := HllProgressData.load_default()
	assert_array(data.resource_ids()).contains_exactly(
		[&"nightmare_essence", &"stickers", &"toy_parts"]
	)
	for resource in data.resource_ids():
		assert_str(data.use_of(resource)).is_not_empty()
		assert_int(data.cap_of(resource)).is_greater(0)
	assert_str(String(data.owner_of(&"stickers"))).is_equal("personal")
	assert_str(String(data.owner_of(&"toy_parts"))).is_equal("campaign")


func test_an_upgrade_adds_a_function_and_not_only_numbers() -> void:
	var data := HllProgressData.load_default()
	for id in data.upgrade_ids():
		var function_id := data.upgrade_function(id)
		assert_bool(function_id != &"").is_true()
		assert_bool(data.function_scope(function_id) != &"").is_true()


func test_a_mission_outcome_pays_what_the_table_says_and_a_copy() -> void:
	var data := HllProgressData.load_default()
	var won := data.grants_for(&"night_battle", &"won")
	assert_int(won[&"toy_parts"]).is_equal(3)
	won[&"toy_parts"] = 99
	assert_int(data.grants_for(&"night_battle", &"won")[&"toy_parts"]).is_equal(3)
	assert_dict(data.grants_for(&"night_battle", &"abandoned")).is_empty()
	assert_dict(data.grants_for(&"nope", &"won")).is_empty()


func test_reward_ids_name_generation_day_mission_and_attempt() -> void:
	var id := HllProgressData.make_reward_id(2, 14, &"night_battle", 3)
	assert_str(id).is_equal("g2_d14_night_battle_a3")
	assert_bool(HllProgressData.is_reward_id(id)).is_true()
	for bad: Variant in ["", "g1", "G1_d1_x_a1", "g1_d1_X_a1", "g1_d1_x_a", 5, null, "g1_d1_x_a1 "]:
		assert_bool(HllProgressData.is_reward_id(bad)).is_false()


func test_a_resource_without_a_use_is_a_problem() -> void:
	var raw := _raw()
	raw["resources"]["toy_parts"]["use"] = "  "
	assert_array(_problems_of(raw)).is_not_empty()


func test_a_resource_nothing_pays_or_buys_is_a_problem() -> void:
	var raw := _raw()
	raw["resources"]["junk"] = {"owner": "campaign", "cap": 5, "use": "nothing"}
	var problems := _problems_of(raw)
	(
		assert_bool(problems.any(func(p: String) -> bool: return p.contains("no mission pays")))
		. is_true()
	)
	(
		assert_bool(
			problems.any(func(p: String) -> bool: return p.contains("nothing can be bought"))
		)
		. is_true()
	)


func test_an_upgrade_with_an_unknown_function_or_equipment_is_a_problem() -> void:
	var raw := _raw()
	raw["upgrades"]["wagon_hitch"]["function"] = "teleport"
	raw["upgrades"]["wagon_lantern"]["equipment"] = "jetpack"
	assert_int(_problems_of(raw).size()).is_equal(2)


func test_an_upgrade_paid_in_a_personal_resource_is_a_problem() -> void:
	var raw := _raw()
	raw["upgrades"]["wagon_hitch"]["cost"] = {"stickers": 2}
	(
		assert_bool(
			_problems_of(raw).any(func(p: String) -> bool: return p.contains("not a campaign"))
		)
		. is_true()
	)


func test_a_requirement_loop_is_a_problem() -> void:
	var raw := _raw()
	raw["upgrades"]["wagon_hitch"]["requires"] = ["wagon_lantern"]
	assert_bool(_problems_of(raw).any(func(p: String) -> bool: return p.contains("loop"))).is_true()


func test_a_grant_above_the_cap_or_of_an_unknown_resource_is_a_problem() -> void:
	var raw := _raw()
	raw["missions"]["night_battle"]["won"]["nightmare_essence"] = 21
	raw["missions"]["night_battle"]["lost"]["gold"] = 1
	assert_int(_problems_of(raw).size()).is_equal(2)


func test_wrong_shapes_are_reported_and_load_nothing() -> void:
	for broken: Variant in [{}, {"version": 1}, {"version": "1"}]:
		var data := HllProgressData.from_dict(broken as Dictionary)
		assert_bool(data.is_valid()).is_false()
		assert_array(data.resource_ids()).is_empty()
	var raw := _raw()
	raw["upgrades"]["wagon_hitch"]["cost"] = "lots"
	assert_bool(HllProgressData.from_dict(raw).is_valid()).is_false()


func test_a_cosmetic_that_costs_more_than_any_cap_is_a_problem() -> void:
	var raw := _raw()
	raw["cosmetics"]["hat_party"]["cost"] = 100
	assert_bool(_problems_of(raw).is_empty()).is_false()
