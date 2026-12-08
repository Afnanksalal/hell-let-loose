extends GdUnitTestSuite
## The sticker shop, its unlock gate and the link to player data (D143, D145, D231).


func test_the_shop_sells_a_cosmetic_for_stickers_once() -> void:
	var catalog := HllItemCatalog.shared()
	var personal := HllPersonalProgress.new()
	personal.balances[&"stickers"] = 10
	var unlocks := HllUnlocks.new()
	var bought := HllItemShop.buy_cosmetic(personal, &"paper_crown", 0, unlocks, catalog)
	assert_bool(bought.ok()).is_true()
	assert_int(bought.outcome).is_equal(HllItemResult.Outcome.BOUGHT)
	assert_int(personal.balance(&"stickers")).is_equal(9)
	assert_bool(personal.owns_cosmetic(&"paper_crown")).is_true()
	var again := HllItemShop.buy_cosmetic(personal, &"paper_crown", 0, unlocks, catalog)
	assert_int(again.status).is_equal(HllItemResult.Status.ALREADY_OWNED)
	assert_int(personal.balance(&"stickers")).is_equal(9)


func test_the_shop_checks_stickers_stage_unlock_and_id() -> void:
	var catalog := HllItemCatalog.shared()
	var personal := HllPersonalProgress.new()
	var unlocks := HllUnlocks.new()
	(
		assert_int(HllItemShop.buy_cosmetic(personal, &"paper_crown", 0, unlocks, catalog).status)
		. is_equal(HllItemResult.Status.INSUFFICIENT)
	)
	personal.balances[&"stickers"] = 50
	(
		assert_int(HllItemShop.buy_cosmetic(personal, &"candle_crown", 0, unlocks, catalog).status)
		. is_equal(HllItemResult.Status.LOCKED)
	)
	(
		assert_int(HllItemShop.buy_cosmetic(personal, &"candle_crown", 9, unlocks, catalog).status)
		. is_equal(HllItemResult.Status.LOCKED)
	)
	(
		assert_int(HllItemShop.buy_cosmetic(personal, &"colander_helm", 1, unlocks, catalog).status)
		. is_equal(HllItemResult.Status.UNKNOWN_COSMETIC)
	)
	(
		assert_int(HllItemShop.buy_cosmetic(personal, &"no_such_hat", 1, unlocks, catalog).status)
		. is_equal(HllItemResult.Status.UNKNOWN_COSMETIC)
	)
	assert_int(personal.balance(&"stickers")).is_equal(50)
	assert_int(personal.cosmetics.size()).is_equal(0)


func test_a_personal_file_with_shop_cosmetics_loads_back() -> void:
	var personal := HllPersonalProgress.new()
	personal.balances[&"stickers"] = 99
	var unlocks := HllUnlocks.new()
	HllItemShop.buy_cosmetic(personal, &"paper_crown", 0, unlocks)
	HllItemShop.buy_cosmetic(personal, &"duck_on_a_stick", 0, unlocks)
	assert_str(HllPersonalProgress.schema_problem(personal.to_dict())).is_empty()
	var loaded := HllPersonalProgress.from_dict(personal.to_dict())
	assert_bool(loaded.owns_cosmetic(&"duck_on_a_stick")).is_true()


func test_owned_cosmetics_are_mirrored_into_the_player_unlock_list_once() -> void:
	var fixture := HllItemFixture.make(16)
	fixture.roll(&"cosmetic", 3, 8)
	var player := HllPlayerData.new()
	var added := HllItemShop.mirror_owned_cosmetics(fixture.section, player)
	assert_int(added).is_greater(0)
	assert_int(HllItemShop.mirror_owned_cosmetics(fixture.section, player)).is_equal(0)
	for entry in fixture.section.items:
		assert_bool(player.is_unlocked(entry.base)).is_true()


func test_the_shop_reads_the_campaign_unlock_list() -> void:
	var catalog := HllItemCatalog.shared()
	var personal := HllPersonalProgress.new()
	personal.balances[&"stickers"] = 50
	var unlocks := HllUnlocks.new()
	var gated: HllCosmeticDef = null
	var stage := -1
	for part in catalog.parts_of(HllItemContent.KIND_COSMETIC):
		var cosmetic := part as HllCosmeticDef
		if gated == null and cosmetic.shop_cost > 0 and cosmetic.unlock_id != &"":
			for at in range(HllItemStage.BABY, HllItemStage.ADULT + 1):
				if stage < 0 and cosmetic.available_at(at):
					gated = cosmetic
					stage = at
	assert_object(gated).is_not_null()
	var refused := HllItemShop.buy_cosmetic(personal, gated.id, stage, unlocks, catalog)
	assert_int(refused.status).is_equal(HllItemResult.Status.LOCKED)
	assert_bool(unlocks.grant(gated.unlock_id, "test")).is_true()
	var bought := HllItemShop.buy_cosmetic(personal, gated.id, stage, unlocks, catalog)
	assert_bool(bought.ok()).is_true()
