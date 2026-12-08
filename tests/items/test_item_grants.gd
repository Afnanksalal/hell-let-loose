extends GdUnitTestSuite
## Rewards, crates, the sticker shop and heirloom unlocks: idempotent grants that tie the
## item section to HllCampaignProgress and HllPersonalProgress (D145, D148).

const SEED: int = 8301
const ACTORS: Array[StringName] = [&"ana"]


func _grants(fixture: HllItemFixture) -> HllItemGrants:
	return HllItemGrants.new(fixture.generator)


func _paid(
	progress: HllCampaignProgress, day: int, outcome: StringName = &"won"
) -> HllProgressResult:
	var id := HllProgressData.make_reward_id(1, day, &"night_battle", 1)
	return progress.award(id, &"night_battle", outcome, ACTORS)


func test_a_paid_reward_drops_ingredients_and_may_drop_an_item() -> void:
	var fixture := HllItemFixture.make(1)
	var progress := HllCampaignProgress.new()
	var grants := _grants(fixture)
	var items := 0
	for day in range(1, 41):
		var result := grants.on_reward(fixture.section, _paid(progress, day), &"won", 2)
		assert_bool(result.ok()).is_true()
		assert_int(result.outcome).is_equal(HllItemResult.Outcome.GRANTED)
		var dropped := 0
		for id: StringName in result.ingredients:
			dropped += int(result.ingredients[id])
		assert_int(dropped).is_equal(3)
		items += result.items.size()
	assert_int(items).is_between(10, 38)
	assert_int(fixture.section.items.size()).is_equal(items)


func test_the_same_reward_never_drops_twice() -> void:
	var fixture := HllItemFixture.make(2)
	var progress := HllCampaignProgress.new()
	var grants := _grants(fixture)
	var paid := _paid(progress, 1)
	assert_bool(grants.on_reward(fixture.section, paid, &"won", 1).ok()).is_true()
	var before := fixture.section.to_dict()
	var again := grants.on_reward(fixture.section, paid, &"won", 1)
	assert_int(again.status).is_equal(HllItemResult.Status.DUPLICATE)
	assert_bool(again.duplicate).is_true()
	assert_dict(fixture.section.to_dict()).is_equal(before)
	var replay := _paid(progress, 1)
	assert_int(replay.status).is_equal(HllProgressResult.Status.DUPLICATE)
	assert_int(grants.on_reward(fixture.section, replay, &"won", 1).status).is_equal(
		HllItemResult.Status.DUPLICATE
	)
	assert_dict(fixture.section.to_dict()).is_equal(before)


func test_a_reload_between_the_reward_and_the_retry_still_blocks_it() -> void:
	var fixture := HllItemFixture.make(3)
	var progress := HllCampaignProgress.new()
	var paid := _paid(progress, 1)
	_grants(fixture).on_reward(fixture.section, paid, &"won", 1)
	var reloaded := HllItemFixture.make(3)
	reloaded.section = HllItemSection.from_dict(fixture.section.to_dict())
	reloaded.novelty = HllNovelty.from_dict(fixture.novelty.to_dict())
	reloaded.generator = HllItemGenerator.new(reloaded.catalog, reloaded.unlocks, reloaded.novelty)
	var again := _grants(reloaded).on_reward(reloaded.section, paid, &"won", 1)
	assert_int(again.status).is_equal(HllItemResult.Status.DUPLICATE)


func test_drops_are_deterministic_from_seed_and_reward_id() -> void:
	var first := HllItemFixture.make(4)
	var second := HllItemFixture.make(4)
	var progress_a := HllCampaignProgress.new()
	var progress_b := HllCampaignProgress.new()
	for day in range(1, 10):
		_grants(first).on_reward(first.section, _paid(progress_a, day), &"won", 2)
		_grants(second).on_reward(second.section, _paid(progress_b, day), &"won", 2)
	assert_dict(first.section.to_dict()).is_equal(second.section.to_dict())
	var other := HllItemFixture.make(5)
	var progress_c := HllCampaignProgress.new()
	for day in range(1, 10):
		_grants(other).on_reward(other.section, _paid(progress_c, day), &"won", 2)
	assert_dict(other.section.to_dict()).is_not_equal(first.section.to_dict())


func test_refused_or_unknown_rewards_drop_nothing() -> void:
	var fixture := HllItemFixture.make(6)
	var grants := _grants(fixture)
	var progress := HllCampaignProgress.new()
	var before := fixture.section.to_dict()
	assert_int(grants.on_reward(fixture.section, null, &"won", 1).status).is_equal(
		HllItemResult.Status.INVALID
	)
	var refused := progress.award("bad id", &"night_battle", &"won", ACTORS)
	assert_int(grants.on_reward(fixture.section, refused, &"won", 1).status).is_equal(
		HllItemResult.Status.INVALID
	)
	(
		assert_int(grants.on_reward(fixture.section, _paid(progress, 1), &"mystery", 1).status)
		. is_equal(HllItemResult.Status.INVALID)
	)
	assert_int(grants.on_reward(fixture.section, _paid(progress, 2), &"won", 12).status).is_equal(
		HllItemResult.Status.INVALID
	)
	assert_dict(fixture.section.to_dict()).is_equal(before)


func test_an_abandoned_mission_drops_nothing_but_is_remembered() -> void:
	var fixture := HllItemFixture.make(7)
	var progress := HllCampaignProgress.new()
	var result := _grants(fixture).on_reward(
		fixture.section, _paid(progress, 1, &"abandoned"), &"abandoned", 1
	)
	assert_bool(result.ok()).is_true()
	assert_int(result.items.size()).is_equal(0)
	assert_dict(result.ingredients).is_empty()


func test_drops_only_use_ingredients_a_character_could_find() -> void:
	var fixture := HllItemFixture.make(8, false)
	var progress := HllCampaignProgress.new()
	for day in range(1, 40):
		_grants(fixture).on_reward(fixture.section, _paid(progress, day), &"won", 0)
	for id: StringName in fixture.section.ingredients:
		var part := fixture.catalog.part(HllItemContent.KIND_INGREDIENT, id) as HllIngredient
		assert_bool(part.craft_only).is_false()
		assert_bool(part.available_at(0)).is_true()
		assert_str(String(part.unlock_id)).is_empty()


func test_a_full_chest_overflows_the_item_but_not_the_claim() -> void:
	var fixture := HllItemFixture.make(9)
	fixture.roll(&"gear", 4, fixture.catalog.tables.limit("max_items"))
	var progress := HllCampaignProgress.new()
	var overflow := 0
	for day in range(1, 30):
		var paid := _paid(progress, day)
		var result := _grants(fixture).on_reward(fixture.section, paid, &"won", 4)
		assert_bool(result.ok()).is_true()
		overflow += result.overflow
		(
			assert_bool(fixture.section.has_claimed(HllItemGrants.REWARD_PREFIX + paid.reward_id))
			. is_true()
		)
	assert_int(overflow).is_greater(3)
	assert_int(fixture.section.items.size()).is_equal(fixture.catalog.tables.limit("max_items"))


func test_a_full_claim_list_refuses_without_dropping() -> void:
	var fixture := HllItemFixture.make(10)
	for i in fixture.catalog.tables.limit("max_claims"):
		fixture.section.claim("filler:%d" % i)
	var progress := HllCampaignProgress.new()
	var before := fixture.section.to_dict()
	(
		assert_int(
			_grants(fixture).on_reward(fixture.section, _paid(progress, 1), &"won", 1).status
		)
		. is_equal(HllItemResult.Status.FULL)
	)
	assert_dict(fixture.section.to_dict()).is_equal(before)


# --- crate -------------------------------------------------------------------------


func test_a_crate_costs_toy_parts_and_makes_one_item() -> void:
	var fixture := HllItemFixture.make(11)
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 10
	var result := _grants(fixture).open_crate(fixture.section, progress, 2)
	assert_bool(result.ok()).is_true()
	assert_int(result.items.size()).is_equal(1)
	assert_int(progress.balance(&"toy_parts")).is_equal(6)
	assert_str(result.items[0].origin).starts_with("crate:")
	assert_str(result.text).contains(result.items[0].display_name)
	assert_bool(fixture.section.has_item(result.items[0].uid)).is_true()


func test_a_crate_without_enough_parts_changes_nothing() -> void:
	var fixture := HllItemFixture.make(12)
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 3
	var before := fixture.section.to_dict()
	var result := _grants(fixture).open_crate(fixture.section, progress, 2)
	assert_int(result.status).is_equal(HllItemResult.Status.INSUFFICIENT)
	assert_int(progress.balance(&"toy_parts")).is_equal(3)
	assert_dict(fixture.section.to_dict()).is_equal(before)


func test_a_crate_with_a_full_chest_keeps_the_parts() -> void:
	var fixture := HllItemFixture.make(13)
	fixture.roll(&"gear", 4, fixture.catalog.tables.limit("max_items"))
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 20
	assert_int(_grants(fixture).open_crate(fixture.section, progress, 4).status).is_equal(
		HllItemResult.Status.FULL
	)
	assert_int(progress.balance(&"toy_parts")).is_equal(20)


func test_crates_never_repeat_a_name_and_a_bad_stage_is_refused() -> void:
	var fixture := HllItemFixture.make(14)
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 99
	var names: Dictionary = {}
	for i in 24:
		var result := _grants(fixture).open_crate(fixture.section, progress, i % 5)
		assert_bool(result.ok()).is_true()
		assert_bool(names.has(result.items[0].display_name)).is_false()
		names[result.items[0].display_name] = true
	assert_int(_grants(fixture).open_crate(fixture.section, progress, 7).status).is_equal(
		HllItemResult.Status.INVALID
	)
	assert_int(progress.balance(&"toy_parts")).is_equal(99 - 24 * 4)


func test_a_crate_cannot_spend_a_resource_the_campaign_does_not_have() -> void:
	var fixture := HllItemFixture.make(15)
	var progress := HllCampaignProgress.new()
	progress.balances.erase(&"toy_parts")
	assert_int(_grants(fixture).open_crate(fixture.section, progress, 2).status).is_equal(
		HllItemResult.Status.INSUFFICIENT
	)


func test_property_random_rewards_and_crates_never_drop_twice_or_overspend() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	for round_index in HllFuzz.env_iterations(10):
		var fixture := HllItemFixture.make(rng.int_in(1, 99999))
		var progress := HllCampaignProgress.new()
		var grants := _grants(fixture)
		var seen_claims: Dictionary = {}
		var spent := 0
		var start := 60
		progress.balances[&"toy_parts"] = start
		for step in 50:
			if rng.chance(0.7):
				var day := rng.int_in(1, 12)
				var paid := _paid(progress, day, rng.pick([&"won", &"lost", &"abandoned"]))
				var result := grants.on_reward(fixture.section, paid, &"won", rng.int_in(0, 4))
				var key := HllProgressData.make_reward_id(1, day, &"night_battle", 1)
				if result.ok():
					assert_bool(seen_claims.has(key)).is_false()
					seen_claims[key] = true
			else:
				var result := grants.open_crate(fixture.section, progress, rng.int_in(0, 4))
				if result.ok():
					spent += 4
			assert_int(progress.balance(&"toy_parts")).is_greater_equal(0)
		var crates := fixture.section.items.filter(
			func(e: HllGeneratedItem) -> bool: return e.origin.begins_with("crate:")
		)
		assert_int(crates.size() * 4).is_equal(spent)
		(
			assert_str(HllItemSection.problem_with(fixture.section.to_dict(), fixture.catalog))
			. is_empty()
		)
