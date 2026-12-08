extends GdUnitTestSuite
## The current save carries the household, the story journal, the generation sections and the
## life sections.
## Every older file reaches it through the migration chain, which adds the missing sections.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const V2_FIXTURE: String = "res://tests/household/fixtures/campaign_v2.json"
const PATH := "user://test_save_upgrade.json"


func after_test() -> void:
	HllSave.delete(PATH)


func _v2_bytes() -> PackedByteArray:
	return FileAccess.get_file_as_bytes(V2_FIXTURE)


func _assert_both_sections(payload: Dictionary) -> void:
	assert_bool(payload.has("household")).is_true()
	assert_bool(payload.has("story")).is_true()
	var back := HllSave.from_payload(payload)
	(
		assert_array(back.keys())
		. contains_exactly_in_any_order(
			[
				"campaign",
				"memory",
				"habits",
				"items",
				"household",
				"story",
				"progression",
				"legacy",
				"chronicle",
				"stages",
				"social",
				"gear",
				"sections",
				"arena",
			]
		)
	)
	assert_dict((back["story"] as HllStoryJournal).objectives).is_empty()
	assert_array(payload["household"]["babies"]).is_not_empty()


func test_the_current_version_is_five() -> void:
	assert_int(HllSaveCodec.CURRENT_VERSION).is_equal(5)


func test_a_version_two_fixture_gains_the_household_and_the_story() -> void:
	var loaded := HllSaveCodec.new().decode(_v2_bytes(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_true()
	assert_int(loaded.version).is_equal(2)
	_assert_both_sections(loaded.payload)
	(
		assert_int((HllSave.from_payload(loaded.payload)["campaign"] as CampaignState).day_index)
		. is_equal(6)
	)


func test_a_version_one_file_passes_through_the_single_step() -> void:
	var loaded := HllSaveCodec.new().decode(HllSaveSamples.legacy_v1_bytes(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_true()
	assert_int(loaded.version).is_equal(1)
	assert_dict(loaded.payload["items"]).is_equal({"items": {}})
	_assert_both_sections(loaded.payload)


func test_the_facade_loads_a_version_two_file_and_writes_the_current_version() -> void:
	HllSaveSamples.write_bytes(PATH, _v2_bytes())
	var loaded := HllSave.load_game(PATH)
	assert_bool(loaded.is_empty()).is_false()
	assert_bool(loaded.has("household")).is_true()
	var story: HllStoryJournal = loaded["story"]
	var error := HllSave.save_game(
		loaded["campaign"], loaded["memory"], loaded["habits"], PATH, null, null, story
	)
	assert_int(error).is_equal(OK)
	var again := HllSave.load_result(PATH)
	assert_bool(again.migrated).is_false()
	assert_int(again.version).is_equal(HllSaveCodec.CURRENT_VERSION)
	_assert_both_sections(again.payload)


func test_a_current_save_without_either_section_is_invalid() -> void:
	for missing: String in ["household", "story"]:
		var body := HllSaveSamples.payload()
		body.erase(missing)
		var text := JSON.stringify(HllSaveCodec.plain_data(body))
		var bytes := HllSaveSamples.envelope("campaign", text)
		assert_int(HllSaveCodec.new().decode(bytes, CAMPAIGN).status).is_equal(
			HllSaveCodec.Status.INVALID
		)
