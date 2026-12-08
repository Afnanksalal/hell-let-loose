extends GdUnitTestSuite
## Owner defaults on items (D228): skills are equipped in three slots, and discarding an item
## gives half its parts back (half the recipe's ingredients, or half the crate's toy parts).


func _host(seed_value: int = 1) -> HllItemHost:
	var fixture := HllItemFixture.make(seed_value)
	fixture.stock(3)
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 40
	return HllItemHost.new(fixture.section, progress, fixture.generator)


func _skills(host: HllItemHost, count: int) -> Array[HllGeneratedItem]:
	var fixture := HllItemFixture.new()
	fixture.catalog = HllItemCatalog.shared()
	fixture.section = host.section
	fixture.unlocks = host.grants.generator.unlocks
	fixture.generator = host.grants.generator
	return fixture.roll(&"skill", 1, count)


func _ask(host: HllItemHost, id: int, kind: String, uid: String) -> HllItemResult:
	return host.handle(1, {"request_id": id, "kind": kind, "uid": uid}, Phase.Id.DAY, id * 1000, 1)


func test_three_skills_fit_and_a_fourth_waits_for_a_free_slot() -> void:
	var host := _host()
	var skills := _skills(host, 4)
	assert_int(skills.size()).is_equal(4)
	for i in 3:
		var on := _ask(host, i + 1, "equip", skills[i].uid)
		assert_bool(on.ok()).is_true()
		assert_int(on.outcome).is_equal(HllItemResult.Outcome.EQUIPPED)
	var full := _ask(host, 4, "equip", skills[3].uid)
	assert_int(full.status).is_equal(HllItemResult.Status.LOCKED)
	assert_int(host.section.equipped.size()).is_equal(HllItemSection.SKILL_SLOTS)
	assert_bool(_ask(host, 5, "unequip", skills[0].uid).ok()).is_true()
	assert_bool(_ask(host, 6, "equip", skills[3].uid).ok()).is_true()
	assert_array(host.section.equipped).contains_exactly(
		[skills[1].uid, skills[2].uid, skills[3].uid]
	)


func test_only_an_owned_skill_can_be_equipped_and_twice_is_refused() -> void:
	var host := _host(2)
	var skills := _skills(host, 1)
	var gear := HllItemFixture.new()
	gear.catalog = HllItemCatalog.shared()
	gear.section = host.section
	gear.unlocks = host.grants.generator.unlocks
	gear.generator = host.grants.generator
	var hat := gear.roll(&"gear", 1, 1)
	assert_int(_ask(host, 1, "equip", hat[0].uid).status).is_equal(HllItemResult.Status.LOCKED)
	assert_int(_ask(host, 2, "equip", "g1i999").status).is_equal(HllItemResult.Status.UNKNOWN_ITEM)
	assert_bool(_ask(host, 3, "equip", skills[0].uid).ok()).is_true()
	assert_int(_ask(host, 4, "equip", skills[0].uid).status).is_equal(HllItemResult.Status.LOCKED)
	assert_int(_ask(host, 5, "unequip", hat[0].uid).status).is_equal(HllItemResult.Status.LOCKED)
	assert_int(_ask(host, 6, "equip", "not a uid").status).is_equal(HllItemResult.Status.INVALID)


func test_an_equipped_skill_that_is_thrown_away_leaves_its_slot() -> void:
	var host := _host(3)
	var skills := _skills(host, 1)
	assert_bool(_ask(host, 1, "equip", skills[0].uid).ok()).is_true()
	assert_bool(_ask(host, 2, "discard", skills[0].uid).ok()).is_true()
	assert_array(host.section.equipped).is_empty()


func test_discarding_a_crafted_item_gives_half_its_ingredients_back() -> void:
	var host := _host(4)
	var crafted := host.handle(
		1,
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": ["sock", "rubber_band"]},
		Phase.Id.DAY,
		0,
		1
	)
	assert_bool(crafted.ok()).is_true()
	var socks := host.section.ingredient_count(&"sock")
	var bands := host.section.ingredient_count(&"rubber_band")
	var gone := _ask(host, 2, "discard", crafted.items[0].uid)
	assert_int(gone.outcome).is_equal(HllItemResult.Outcome.DISCARDED)
	# Two ingredients, so one comes back: the first in sorted order.
	assert_int(host.section.ingredient_count(&"rubber_band")).is_equal(bands + 1)
	assert_int(host.section.ingredient_count(&"sock")).is_equal(socks)
	assert_dict(gone.ingredients).is_equal({&"rubber_band": 1})


func test_discarding_a_crate_item_gives_half_the_toy_parts_back() -> void:
	var host := _host(5)
	var opened := host.handle(1, {"request_id": 1, "kind": "open_crate"}, Phase.Id.DAY, 0, 1)
	assert_bool(opened.ok()).is_true()
	var paid := host.progress.balance(&"toy_parts")
	assert_bool(_ask(host, 2, "discard", opened.items[0].uid).ok()).is_true()
	var cost := int(host.grants.tables.crate_cost()[&"toy_parts"])
	assert_int(host.progress.balance(&"toy_parts")).is_equal(paid + cost / 2)


func test_an_heirloom_is_never_discarded_and_refunds_nothing() -> void:
	var host := _host(6)
	var opened := host.handle(1, {"request_id": 1, "kind": "open_crate"}, Phase.Id.DAY, 0, 1)
	opened.items[0].heirloom = 1
	var before := host.progress.balance(&"toy_parts")
	assert_int(_ask(host, 2, "discard", opened.items[0].uid).status).is_equal(
		HllItemResult.Status.LOCKED
	)
	assert_int(host.progress.balance(&"toy_parts")).is_equal(before)


func test_the_equipped_list_is_saved_and_checked() -> void:
	var host := _host(7)
	var skills := _skills(host, 1)
	_ask(host, 1, "equip", skills[0].uid)
	var raw := HllSaveCodec.plain_data(host.section.to_dict()) as Dictionary
	assert_str(HllItemSection.problem_with(raw)).is_empty()
	var back := HllItemSection.from_dict(raw)
	assert_array(back.equipped).is_equal(host.section.equipped)
	var ghost := raw.duplicate(true)
	ghost["equipped"] = ["g1i999"]
	assert_str(HllItemSection.problem_with(ghost)).contains("not an owned skill")
	var twice := raw.duplicate(true)
	twice["equipped"] = [skills[0].uid, skills[0].uid]
	assert_str(HllItemSection.problem_with(twice)).is_not_empty()
	var many := raw.duplicate(true)
	many["equipped"] = ["g1i1", "g1i2", "g1i3", "g1i4"]
	assert_str(HllItemSection.problem_with(many)).is_not_empty()


func test_any_sequence_of_equip_requests_keeps_at_most_three_owned_skills_property() -> void:
	for round_index in HllFuzz.env_iterations(20):
		var rng := HllTestRng.new(HllFuzz.env_seed(53) + round_index)
		var host := _host(round_index + 10)
		var skills := _skills(host, 5)
		for step in 30:
			var pick := skills[rng.int_in(0, skills.size() - 1)]
			var kind := "equip" if rng.int_in(0, 2) > 0 else "unequip"
			_ask(host, step + 1, kind, pick.uid)
			assert_int(host.section.equipped.size()).is_less_equal(HllItemSection.SKILL_SLOTS)
			for uid in host.section.equipped:
				assert_str(String(host.section.item(uid).kind)).is_equal("skill")
