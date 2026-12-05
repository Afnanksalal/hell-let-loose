extends GdUnitTestSuite
## The sticker shop, the unlock and novelty adapters and the link to player data (D143, D145).


func test_the_shop_sells_a_cosmetic_for_stickers_once() -> void:
	var catalog := HllItemCatalog.shared()
	var personal := HllPersonalProgress.new()
	personal.balances[&"stickers"] = 10
	var unlocks := HllItemUnlocks.new()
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
	var unlocks := HllItemUnlocks.new()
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
	var unlocks := HllItemUnlocks.new()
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


func test_unlock_adapter_uses_a_source_when_it_has_the_interface() -> void:
	var local := HllItemUnlocks.new()
	assert_bool(local.uses_source()).is_false()
	assert_bool(local.is_unlocked(&"")).is_true()
	assert_bool(local.is_unlocked(&"room_attic")).is_false()
	assert_bool(local.grant(&"room_attic", "test")).is_true()
	assert_bool(local.grant(&"room_attic", "test")).is_false()
	assert_bool(local.grant(&"Bad Id", "test")).is_false()
	assert_bool(local.is_unlocked(&"room_attic")).is_true()
	var source := FakeUnlocks.new()
	var adapter := HllItemUnlocks.new(source)
	assert_bool(adapter.uses_source()).is_true()
	assert_bool(adapter.is_unlocked(&"room_kitchen")).is_false()
	assert_bool(adapter.grant(&"room_kitchen", "met the sock monster")).is_true()
	assert_bool(source.ids.has(&"room_kitchen")).is_true()
	assert_str(source.causes[0]).is_equal("met the sock monster")
	assert_bool(HllItemUnlocks.new(RefCounted.new()).uses_source()).is_false()


func test_novelty_adapter_uses_a_source_and_otherwise_counts_locally() -> void:
	var counts: Dictionary = {}
	var local := HllItemNovelty.new(counts)
	assert_float(local.score(&"affix", "soggy")).is_equal(1.0)
	local.mark(&"affix", "soggy")
	local.mark(&"affix", "soggy")
	assert_float(local.score(&"affix", "soggy")).is_equal_approx(1.0 / 3.0, 0.0001)
	assert_int(int(counts["affix:soggy"])).is_equal(2)
	var capped := HllItemNovelty.new({}, null, 2)
	for i in 5:
		capped.mark(&"a", str(i))
	assert_float(capped.score(&"a", "4")).is_equal(1.0)
	var source := FakeNovelty.new()
	var adapter := HllItemNovelty.new({}, source)
	assert_bool(adapter.uses_source()).is_true()
	assert_float(adapter.score(&"affix", "soggy")).is_equal(0.25)
	adapter.mark(&"affix", "soggy")
	assert_int(source.marks).is_equal(1)
	source.reply = 7.5
	assert_float(adapter.score(&"affix", "soggy")).is_equal(1.0)


class FakeUnlocks:
	extends RefCounted
	var ids: Array[StringName] = []
	var causes: Array[String] = []

	func is_unlocked(id: StringName) -> bool:
		return ids.has(id)

	func grant(id: StringName, cause: String) -> void:
		ids.append(id)
		causes.append(cause)


class FakeNovelty:
	extends RefCounted
	var marks: int = 0
	var reply: float = 0.25

	func score(_kind: StringName, _key: String) -> float:
		return reply

	func mark(_kind: StringName, _key: String) -> void:
		marks += 1
