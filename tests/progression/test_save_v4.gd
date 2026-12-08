extends GdUnitTestSuite
## Campaign save version 4: rewards, generation record and chronicle. Files of versions 1, 2
## and 3 reach it (and the versions after it) through the migration chain with everything they
## held kept.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const FIXTURES: String = "res://tests/progression/fixtures/"
const PATH := "user://test_save_v4.json"
const NEW_SECTIONS: Array[String] = ["progression", "legacy", "chronicle"]


func after_test() -> void:
	HllSaveStore.delete(PATH)


func _fixture(name: String) -> PackedByteArray:
	var bytes := FileAccess.get_file_as_bytes(FIXTURES + name)
	assert_int(bytes.size()).is_greater(0)
	return bytes


func _assert_first_generation(payload: Dictionary) -> void:
	for section in NEW_SECTIONS:
		assert_bool(payload.has(section)).is_true()
	assert_dict(payload["progression"]["balances"]).is_equal(
		{"nightmare_essence": 0, "toy_parts": 0}
	)
	assert_array(payload["progression"]["claimed"]).is_empty()
	assert_int(payload["legacy"]["generation"]).is_equal(1)
	assert_dict(payload["legacy"]["stages"]).is_empty()
	assert_dict(payload["chronicle"]["records"]).is_empty()
	var objects := HllSave.from_payload(payload)
	assert_bool(objects["progression"] is HllCampaignProgress).is_true()
	assert_bool(objects["legacy"] is HllLegacy).is_true()
	assert_bool(objects["chronicle"] is HllMemoryBook).is_true()


func test_four_is_followed_by_five_and_the_oldest_is_still_one() -> void:
	assert_int(HllSaveCodec.CURRENT_VERSION).is_equal(5)
	assert_int(HllSaveCodec.OLDEST_VERSION).is_equal(1)


func test_a_version_one_fixture_upgrades_through_every_step() -> void:
	var loaded := HllSaveCodec.new().decode(_fixture("campaign_v1.json"), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(1)
	assert_bool(loaded.migrated).is_true()
	_assert_first_generation(loaded.payload)
	assert_int(loaded.payload["campaign"]["day_index"]).is_equal(6)
	assert_bool(loaded.payload["campaign"]["qualities"]["vase_broken"]).is_true()
	assert_float(loaded.payload["memory"]["entries"]["binky_blast"]["strength"]).is_equal(0.7)


func test_a_version_two_fixture_upgrades_through_every_step() -> void:
	var loaded := HllSaveCodec.new().decode(_fixture("campaign_v2.json"), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(2)
	assert_bool(loaded.migrated).is_true()
	_assert_first_generation(loaded.payload)
	assert_int(loaded.payload["campaign"]["day_index"]).is_equal(6)


func test_a_version_three_fixture_gains_only_the_new_sections() -> void:
	var codec := HllSaveCodec.new()
	var loaded := codec.decode(_fixture("campaign_v3.json"), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(3)
	assert_bool(loaded.migrated).is_true()
	_assert_first_generation(loaded.payload)
	var json := JSON.new()
	json.parse(_fixture("campaign_v3.json").get_string_from_utf8())
	var old_payload := JSON.new()
	old_payload.parse((json.data as Dictionary)["payload"] as String)
	for section: String in old_payload.data:
		assert_that(loaded.payload[section]).is_equal(
			HllSaveCodec.revive(old_payload.data[section])
		)


func test_a_migrated_save_is_written_back_as_the_current_version_and_stays_stable() -> void:
	HllSaveSamples.write_bytes(PATH, _fixture("campaign_v3.json"))
	var loaded := HllSave.load_game(PATH)
	assert_bool(loaded.is_empty()).is_false()
	var error := HllSave.save_game(
		loaded["campaign"],
		loaded["memory"],
		loaded["habits"],
		PATH,
		null,
		null,
		loaded["story"],
		loaded["progression"],
		loaded["legacy"],
		loaded["chronicle"]
	)
	assert_int(error).is_equal(OK)
	var again := HllSave.load_result(PATH)
	assert_int(again.version).is_equal(HllSaveCodec.CURRENT_VERSION)
	assert_bool(again.migrated).is_false()
	assert_dict(again.payload["progression"]).is_equal(HllCampaignProgress.empty_dict())


func test_a_player_file_of_version_three_is_still_readable() -> void:
	var loaded := HllSaveCodec.new().decode(_fixture("player_v3.json"), HllSaveCodec.KIND_PLAYER)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_str(loaded.payload["name"]).is_equal("Ana")
	assert_array(loaded.payload["unlocked"]).contains_exactly(["hat_party", "sock_stripe"])


func test_the_player_schema_has_the_identity_look_and_no_progression() -> void:
	assert_array(HllSaveCodec.player_schema()["required"]).contains_exactly(
		["name", "look", "unlocked"]
	)
	assert_bool(HllSaveCodec.player_schema()["strict"]).is_true()


func test_rewards_upgrades_and_generation_data_round_trip_through_the_file() -> void:
	var payload := HllProgressionSamples.finished_payload()
	var codec := HllSaveCodec.new()
	var encoded := codec.encode(CAMPAIGN, payload)
	assert_bool(encoded.ok()).is_true()
	var loaded := codec.decode(encoded.text.to_utf8_buffer(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_false()
	var back := HllSave.from_payload(loaded.payload)
	var progress: HllCampaignProgress = back["progression"]
	assert_bool(progress.owns_upgrade(&"wagon_hitch")).is_true()
	assert_bool(progress.has_claimed("g1_d1_night_battle_a1")).is_true()
	assert_int((back["legacy"] as HllLegacy).stage_of(&"ana")).is_equal(4)
	assert_int((back["chronicle"] as HllMemoryBook).records.size()).is_equal(2)


func test_a_current_save_missing_a_new_section_is_invalid() -> void:
	for missing in NEW_SECTIONS:
		var body := HllSaveSamples.payload()
		body.erase(missing)
		assert_bool(HllSaveCodec.new().encode(CAMPAIGN, body).ok()).is_false()
		var text := JSON.stringify(HllSaveCodec.plain_data(body))
		var raw := HllSaveSamples.envelope("campaign", text)
		assert_int(HllSaveCodec.new().decode(raw, CAMPAIGN).status).is_equal(
			HllSaveCodec.Status.INVALID
		)


func test_damaged_new_sections_are_refused_with_a_reason() -> void:
	var mutations: Array[Callable] = [
		func(p: Dictionary) -> void: p["progression"]["balances"]["toy_parts"] = "many",
		func(p: Dictionary) -> void: p["progression"]["claimed"] = "none",
		func(p: Dictionary) -> void: p["legacy"]["generation"] = 0,
		func(p: Dictionary) -> void: p["legacy"]["archives"] = [{"generation": 1}],
		func(p: Dictionary) -> void: p["legacy"]["extra"] = 1,
		func(p: Dictionary) -> void: p["chronicle"]["records"]["x"] = {"kind": "story"},
		func(p: Dictionary) -> void: p["chronicle"]["processed"] = [],
	]
	for mutate in mutations:
		var body := HllSaveSamples.payload()
		mutate.call(body)
		var encoded := HllSaveCodec.new().encode(CAMPAIGN, body)
		assert_bool(encoded.ok()).is_false()
		assert_str(encoded.error).is_not_empty()


func test_a_save_with_an_upgrade_the_game_does_not_know_is_not_loaded() -> void:
	var body := HllSaveSamples.payload()
	body["progression"]["upgrades"] = ["jetpack"]
	assert_bool(HllSaveStore.new().write(PATH, CAMPAIGN, body).ok()).is_true()
	var loaded := HllSave.load_result(PATH)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.INVALID)
	assert_dict(HllSave.load_game(PATH)).is_empty()


func test_a_newer_version_is_refused_and_never_overwritten() -> void:
	var future := HllSaveSamples.envelope("campaign", "{}", HllSaveCodec.CURRENT_VERSION + 1)
	var loaded := HllSaveCodec.new().decode(future, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.UNSUPPORTED)
