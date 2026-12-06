extends GdUnitTestSuite
## Campaign save version 5 (D222): the life sections `stages`, `social` and `gear`. A version 4
## file gains their empty defaults through one migration step, keeps everything it held, and
## has any stage it wrote as an old name (infancy to adulthood) turned into the stage's index.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const FIXTURE: String = "res://tests/progression/fixtures/campaign_v4.json"
const PATH := "user://test_save_v5.json"
const LIFE: Array[String] = ["stages", "social", "gear"]


func after_test() -> void:
	HllSaveStore.delete(PATH)


func _fixture() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FIXTURE)


func test_the_version_is_five() -> void:
	assert_int(HllSaveCodec.CURRENT_VERSION).is_equal(5)


func test_a_version_four_fixture_gains_the_life_sections_and_keeps_the_rest() -> void:
	var loaded := HllSaveCodec.new().decode(_fixture(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(4)
	assert_bool(loaded.migrated).is_true()
	for section in LIFE:
		assert_bool(loaded.payload.has(section)).is_true()
	var stages := HllStageBook.from_dict(loaded.payload["stages"] as Dictionary)
	assert_dict(stages.to_dict()).is_equal(HllStageBook.empty_dict())
	assert_int(int(loaded.payload["social"]["generation"])).is_equal(1)
	assert_array(loaded.payload["gear"]["items"]).is_empty()
	assert_int(loaded.payload["campaign"]["day_index"]).is_equal(6)
	assert_int(loaded.payload["progression"]["balances"]["toy_parts"]).is_equal(6)
	# The stage an older build wrote as a name is the stage's index now.
	assert_int(loaded.payload["legacy"]["stages"]["ana"]["stage"]).is_equal(1)
	assert_int(loaded.payload["legacy"]["stages"]["baby_1"]["stage"]).is_equal(1)


func test_older_files_reach_version_five_through_the_whole_chain() -> void:
	for name in ["campaign_v1.json", "campaign_v2.json", "campaign_v3.json"]:
		var bytes := FileAccess.get_file_as_bytes("res://tests/progression/fixtures/" + name)
		var loaded := HllSaveCodec.new().decode(bytes, CAMPAIGN)
		assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
		for section in LIFE:
			assert_bool(loaded.payload.has(section)).is_true()


func test_the_migration_takes_the_generation_from_the_legacy() -> void:
	var payload := HllSaveSamples.payload()
	for section in LIFE:
		payload.erase(section)
	payload["legacy"]["generation"] = 3
	var upgraded: Dictionary = HllSaveCodec._migrate_v4_to_v5(payload.duplicate(true))
	assert_int(int(upgraded["social"]["generation"])).is_equal(3)
	assert_int(int(upgraded["gear"]["generation"])).is_equal(3)
	var player := {"name": "Ana", "look": {}, "unlocked": []}
	assert_dict(HllSaveCodec._migrate_v4_to_v5(player.duplicate())).is_equal(player)


func test_a_migrated_file_is_written_back_as_version_five_and_stays_stable() -> void:
	HllSaveSamples.write_bytes(PATH, _fixture())
	var loaded := HllSave.load_game(PATH)
	assert_bool(loaded.is_empty()).is_false()
	var payload := HllSave.payload_of(
		loaded["campaign"],
		loaded["memory"],
		loaded["habits"],
		null,
		null,
		loaded["story"],
		loaded["progression"],
		loaded["legacy"],
		loaded["chronicle"]
	)
	for section in LIFE:
		payload[section] = loaded[section]
	assert_int(HllSave.write_payload(payload, PATH)).is_equal(OK)
	var again := HllSave.load_result(PATH)
	assert_int(again.version).is_equal(5)
	assert_bool(again.migrated).is_false()


func test_a_current_save_missing_or_damaging_a_life_section_is_refused() -> void:
	for missing in LIFE:
		var body := HllSaveSamples.payload()
		body.erase(missing)
		assert_bool(HllSaveCodec.new().encode(CAMPAIGN, body).ok()).is_false()
	var mutations: Array[Callable] = [
		func(p: Dictionary) -> void: p["stages"]["last_season"] = -1,
		func(p: Dictionary) -> void: p["social"]["tokens"] = "lots",
		func(p: Dictionary) -> void: p["gear"]["equipped"] = ["x", "y", "z", "w"],
		func(p: Dictionary) -> void: p["gear"]["generation"] = 0,
	]
	for mutate in mutations:
		var body := HllSaveSamples.payload()
		mutate.call(body)
		assert_bool(HllSaveCodec.new().encode(CAMPAIGN, body).ok()).is_false()


func test_the_life_sections_survive_any_damage_without_a_crash_property() -> void:
	var base := HllSaveCodec.plain_data(HllSaveSamples.payload()) as Dictionary
	for round_index in HllFuzz.env_iterations(40):
		var rng := HllTestRng.new(HllFuzz.env_seed(29) + round_index)
		var body := base.duplicate(true)
		var section: Dictionary = body[LIFE[rng.int_in(0, LIFE.size() - 1)]]
		var keys := section.keys()
		var key: Variant = keys[rng.int_in(0, keys.size() - 1)]
		section[key] = rng.pick([null, -1, "x", [], {}, 1.5, rng.text(8)])
		var text := JSON.stringify(body)
		var loaded := HllSaveCodec.new().decode(HllSaveSamples.envelope("campaign", text), CAMPAIGN)
		assert_bool(loaded.ok() or loaded.status == HllSaveCodec.Status.INVALID).is_true()


func test_old_stage_names_become_the_new_ids() -> void:
	assert_str(String(HllStageNames.from_old(&"infancy"))).is_equal("baby")
	assert_str(String(HllStageNames.from_old(&"adolescence"))).is_equal("teen")
	assert_str(String(HllStageNames.from_old(&"kid"))).is_equal("kid")
	assert_str(String(HllStageNames.from_old(&"retired"))).is_empty()
	assert_int(HllStageNames.index_of("adulthood")).is_equal(4)
	assert_int(HllStageNames.index_of(2)).is_equal(2)
	assert_int(HllStageNames.index_of(9)).is_equal(-1)
	assert_int(HllStageNames.index_of(null)).is_equal(-1)
	var legacy := {"stages": {"a": {"stage": "childhood"}, "b": {"stage": 3}, "c": {"stage": "x"}}}
	assert_int(HllStageNames.migrate_legacy(legacy)).is_equal(1)
	assert_int(legacy["stages"]["a"]["stage"]).is_equal(2)
	assert_str(String(legacy["stages"]["c"]["stage"])).is_equal("x")
	assert_int(HllStageNames.migrate_legacy({"stages": "none"})).is_equal(0)


func test_every_stage_list_uses_the_same_ids() -> void:
	var rules := HllAgeRules.load_default()
	var catalogue := HllStageCatalogue.load_default()
	for i in HllStageNames.IDS.size():
		assert_str(String(rules.stage_id(i))).is_equal(String(HllStageNames.IDS[i]))
		assert_str(String(catalogue.at(i).id)).is_equal(String(HllStageNames.IDS[i]))
		assert_str(String(HllItemStage.id_of(i))).is_equal(String(HllStageNames.IDS[i]))
	assert_str(String(HllInheritance.load_default().final_stage)).is_equal("adult")
