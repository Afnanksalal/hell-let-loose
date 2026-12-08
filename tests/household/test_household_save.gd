extends GdUnitTestSuite
## The household in the versioned save: round trip, the version 2 upgrade, and corrupt or
## hostile household data.

const ANA: StringName = HouseholdFixture.ANA
const BO: StringName = HouseholdFixture.BO
const CAMPAIGN: StringName = HllSaveCodec.KIND_CAMPAIGN
const V2_FIXTURE: String = "res://tests/household/fixtures/campaign_v2.json"
const PATH: String = "user://household_test_save.json"

var _store: HllSaveStore


func before_test() -> void:
	_store = HllSaveStore.new()
	HllSaveStore.delete(PATH)


func after_test() -> void:
	HllSaveStore.delete(PATH)


## A household with some history in every part of the save.
func _played() -> HouseholdFixture:
	var fx := HouseholdFixture.new(21)
	fx.wait(3)
	fx.engine.suspicion.add_amount(&"seen_mischief", 30.0, 0, 0)
	var cookie := fx.take_cookie(ANA)
	fx.send_full(ANA, &"kitchen", fx.req("eat", String(cookie)))
	fx.send(ANA, "take", &"nursery", "flashlight")
	fx.go(Phase.Id.SUNSET)
	for i in range(3):
		fx.send(ANA, "climb", &"nursery")
		fx.wait(1)
	fx.engine.report_room(ANA, &"hall")
	return fx


func _save_and_load(fx: HouseholdFixture) -> Dictionary:
	var state := HllSaveSamples.campaign()
	var memory := HllSaveSamples.memory(state)
	var habits := HllSaveSamples.habits(state)
	assert_int(HllSave.save_game(state, memory, habits, PATH, null, fx.engine)).is_equal(OK)
	return HllSave.load_game(PATH)


func test_a_household_survives_save_and_load_exactly() -> void:
	var fx := _played()
	var loaded := _save_and_load(fx)
	assert_bool(loaded.is_empty()).is_false()
	var again := HouseholdFixture.new(1)
	assert_str(again.engine.restore(loaded["household"], loaded["items"])).is_empty()
	assert_dict(HllSaveCodec.plain_data(again.engine.to_dict())).is_equal(
		HllSaveCodec.plain_data(fx.engine.to_dict())
	)
	assert_dict(again.engine.ledger.to_dict()).is_equal(fx.engine.ledger.to_dict())
	assert_array(again.engine.check_invariants()).is_empty()


func test_the_restored_household_carries_on_the_same_way() -> void:
	var fx := _played()
	var loaded := _save_and_load(fx)
	var again := HouseholdFixture.new(99)
	assert_str(again.engine.restore(loaded["household"], loaded["items"])).is_empty()
	again.clock.now_msec = fx.clock.now_msec
	again.engine.rebase_clock(fx.clock.now_msec)
	var one := fx.go(Phase.Id.NIGHT)
	var two := again.go(Phase.Id.NIGHT)
	assert_int(one.events.size()).is_equal(two.events.size())
	fx.go(Phase.Id.DAWN)
	again.go(Phase.Id.DAWN)
	fx.wait(40)
	again.wait(40)
	assert_dict(HllSaveCodec.plain_data(again.engine.to_dict())).is_equal(
		HllSaveCodec.plain_data(fx.engine.to_dict())
	)


func test_the_save_is_the_current_version_and_names_the_household() -> void:
	var fx := _played()
	_save_and_load(fx)
	var loaded := HllSave.load_result(PATH)
	assert_int(loaded.version).is_equal(HllSaveCodec.CURRENT_VERSION)
	assert_bool(loaded.payload.has("household")).is_true()
	assert_int(int(loaded.payload["household"]["phase"])).is_equal(Phase.Id.SUNSET)


func test_the_household_ledger_is_the_saved_items() -> void:
	var fx := _played()
	var payload := HllSave.payload_of(
		HllSaveSamples.campaign(),
		HllSaveSamples.memory(HllSaveSamples.campaign()),
		HllSaveSamples.habits(HllSaveSamples.campaign()),
		HllItemLedger.new(),
		fx.engine
	)
	assert_dict(payload["items"]).is_equal(fx.engine.ledger.to_dict())


# --- the version 2 upgrade -----------------------------------------------------------


func _v2_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(V2_FIXTURE)


func test_a_version_two_save_upgrades_with_a_fresh_household() -> void:
	var loaded := HllSaveCodec.new().decode(_v2_bytes(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_true()
	assert_int(loaded.version).is_equal(2)
	var household: Dictionary = loaded.payload["household"]
	assert_int(int(household["phase"])).is_equal(Phase.Id.DAY)
	assert_float(float(household["suspicion"]["value"])).is_equal(0.0)
	assert_array(household["babies"]).is_equal(["baby_1"])
	# The rest of the campaign is untouched.
	var back := HllSave.from_payload(loaded.payload)
	assert_int((back["campaign"] as CampaignState).day_index).is_equal(6)


func test_an_upgraded_household_starts_fresh_for_a_different_party() -> void:
	var loaded := HllSaveCodec.new().decode(_v2_bytes(), CAMPAIGN)
	var fx := HouseholdFixture.new()
	var before := fx.engine.to_dict()
	var problem := fx.engine.restore(loaded.payload["household"], loaded.payload["items"])
	assert_str(problem).is_not_empty()
	# Refused: the live household is exactly as it was.
	assert_dict(HllSaveCodec.plain_data(fx.engine.to_dict())).is_equal(
		HllSaveCodec.plain_data(before)
	)


func test_an_upgraded_household_with_no_items_is_not_adopted_either() -> void:
	var loaded := HllSaveCodec.new().decode(_v2_bytes(), CAMPAIGN)
	var solo := HouseholdFixture.new(1, [&"baby_1"])
	var problem := solo.engine.restore(loaded.payload["household"], loaded.payload["items"])
	assert_str(problem).contains("household items")


func test_the_version_two_fixture_has_no_household() -> void:
	var data: Dictionary = JSON.parse_string(_v2_bytes().get_string_from_utf8())
	assert_int(int(data["version"])).is_equal(2)
	var payload: Dictionary = JSON.parse_string(data["payload"])
	assert_bool(payload.has("household")).is_false()
	assert_bool(payload.has("items")).is_true()


# --- corrupt and hostile data ----------------------------------------------------------


func _mutated(change: Callable) -> Dictionary:
	var fx := _played()
	var payload := HllSave.payload_of(
		HllSaveSamples.campaign(),
		HllSaveSamples.memory(HllSaveSamples.campaign()),
		HllSaveSamples.habits(HllSaveSamples.campaign()),
		null,
		fx.engine
	)
	var plain: Dictionary = HllSaveCodec.plain_data(payload)
	change.call(plain["household"])
	return plain


func test_the_codec_refuses_household_data_that_breaks_the_schema() -> void:
	var cases: Array[Callable] = [
		func(h: Dictionary) -> void: h["phase"] = 9,
		func(h: Dictionary) -> void: h["day"] = -1,
		func(h: Dictionary) -> void: h["babies"] = [],
		func(h: Dictionary) -> void: h["babies"] = ["Bad Id"],
		func(h: Dictionary) -> void: h["suspicion"]["value"] = 5000.0,
		func(h: Dictionary) -> void: h["needs"]["ana"]["levels"]["hunger"] = 3.0,
		func(h: Dictionary) -> void: h["needs"]["ana"]["levels"].erase("rest"),
		func(h: Dictionary) -> void: h["escape"]["stages"]["ana"] = 99,
		func(h: Dictionary) -> void:
			h["powers"]["actors"]["ana"]["active"] = [{"id": "x", "nights": 0}],
		func(h: Dictionary) -> void: h["extra_field"] = 1,
		func(h: Dictionary) -> void: h.erase("parent"),
		func(h: Dictionary) -> void: h["next_day"]["headline"] = "x".repeat(500),
		func(h: Dictionary) -> void: h["dog_friend"] = "yes",
	]
	var codec := HllSaveCodec.new()
	for change in cases:
		var encoded := codec.encode(CAMPAIGN, _mutated(change))
		assert_bool(encoded.ok()).is_false()


func test_engine_restore_refuses_bad_data_and_leaves_the_household_alone() -> void:
	var fx := _played()
	var good := fx.engine.to_dict()
	var items := fx.engine.ledger.to_dict()
	var before: Dictionary = HllSaveCodec.plain_data(fx.engine.to_dict())
	var bad_cases: Array[Callable] = [
		func(h: Dictionary) -> void: h["babies"] = ["ana", "carl"],
		func(h: Dictionary) -> void: h["phase"] = 12,
		func(h: Dictionary) -> void: h["suspicion"]["log"] = "nope",
		func(h: Dictionary) -> void: h["needs"].erase("bo"),
		func(h: Dictionary) -> void: h["parent"]["investigate_room"] = "attic",
		func(h: Dictionary) -> void: h["night_outcome"] = "draw",
	]
	for change in bad_cases:
		var copy: Dictionary = HllSaveCodec.plain_data(good.duplicate(true))
		change.call(copy)
		assert_str(fx.engine.restore(copy, items)).is_not_empty()
		assert_dict(HllSaveCodec.plain_data(fx.engine.to_dict())).is_equal(before)
	assert_str(fx.engine.restore("not a dictionary", items)).is_not_empty()
	assert_str(fx.engine.restore(null, items)).is_not_empty()
	assert_str(fx.engine.restore(good, "nope")).is_not_empty()
	assert_str(fx.engine.restore(good, {"items": {"x": 1}})).is_not_empty()
	assert_dict(HllSaveCodec.plain_data(fx.engine.to_dict())).is_equal(before)


func test_a_ledger_that_disagrees_with_the_household_is_refused() -> void:
	var fx := _played()
	var items := fx.engine.ledger.to_dict()
	items["items"]["cookie_1"]["place"] = "held:nobody_at_all_but_valid"
	items["items"]["flashlight"]["place"] = "world:no_such_spot"
	var before: Dictionary = HllSaveCodec.plain_data(fx.engine.to_dict())
	assert_str(fx.engine.restore(fx.engine.to_dict(), items)).is_not_empty()
	assert_dict(HllSaveCodec.plain_data(fx.engine.to_dict())).is_equal(before)


func test_items_held_by_someone_who_left_are_put_on_the_floor() -> void:
	var fx := _played()
	var items := fx.engine.ledger.to_dict()
	items["items"]["toy_1"]["place"] = "held:a_baby_who_left"
	var again := HouseholdFixture.new(5)
	assert_str(again.engine.restore(fx.engine.to_dict(), items)).is_empty()
	assert_str(again.engine.ledger.spot_of(&"toy_1")).is_equal(String(HllHouseItems.SPOT_FLOOR))


func test_a_saved_household_from_a_tuning_with_fewer_powers_loads() -> void:
	var fx := _played()
	var data := fx.engine.to_dict()
	var plain: Dictionary = HllSaveCodec.plain_data(data)
	plain["powers"]["actors"]["ana"]["active"].append({"id": "retired_power", "nights": 2})
	var again := HouseholdFixture.new(5)
	assert_str(again.engine.restore(plain, fx.engine.ledger.to_dict())).is_empty()
	assert_int(again.engine.powers.active(ANA).size()).is_equal(fx.engine.powers.active(ANA).size())


func test_the_saved_state_stays_small() -> void:
	var fx := HouseholdFixture.new(3, [&"a", &"b", &"c", &"d", &"e", &"f"])
	for i in range(3):
		fx.idle_cycle()
	var text := JSON.stringify(HllSaveCodec.plain_data(fx.engine.to_dict()))
	assert_int(text.length()).is_less(60000)
	assert_int(fx.engine.ledger.item_ids().size()).is_less(HllItemLedger.MAX_ITEMS)
