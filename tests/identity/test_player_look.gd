extends GdUnitTestSuite
## The player's character in their own file: version 4 holds a look, version 3 files
## (onesie and skin numbers) migrate into one, and the campaign version never moves.

const STATUS := HllSaveCodec.Status
const PLAYER := HllSaveCodec.KIND_PLAYER
const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const FIXTURES: String = "res://tests/identity/fixtures/"
const PATH: String = "user://test_player_look.json"


func after_test() -> void:
	HllSaveStore.delete(PATH)


func _fixture(name: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(FIXTURES + name)


func _decode(bytes: PackedByteArray) -> HllSaveCodec.Loaded:
	return HllSaveCodec.new().decode(bytes, PLAYER)


# --- versions -----------------------------------------------------------------------


func test_only_the_player_version_moved() -> void:
	var codec := HllSaveCodec.new()
	assert_int(HllSaveCodec.PLAYER_VERSION).is_equal(4)
	assert_int(codec.version_for(PLAYER)).is_equal(4)
	assert_int(codec.version_for(CAMPAIGN)).is_equal(HllSaveCodec.CURRENT_VERSION)
	var data: Dictionary = JSON.parse_string(
		HllSaveSamples.encode_campaign().get_string_from_utf8()
	)
	assert_int(int(data["version"])).is_equal(HllSaveCodec.CURRENT_VERSION)
	var player: Dictionary = JSON.parse_string(
		HllSaveSamples.encode_player().get_string_from_utf8()
	)
	assert_int(int(player["version"])).is_equal(HllSaveCodec.PLAYER_VERSION)


func test_a_campaign_version_change_does_not_change_the_player_file() -> void:
	var future := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	var encoded := future.encode(PLAYER, HllSaveSamples.player().to_dict())
	assert_bool(encoded.ok()).is_true()
	var data: Dictionary = JSON.parse_string(encoded.text)
	assert_int(int(data["version"])).is_equal(HllSaveCodec.PLAYER_VERSION)
	assert_int(future.decode(encoded.text.to_utf8_buffer(), PLAYER).status).is_equal(STATUS.OK)


func test_a_player_file_from_a_newer_game_is_reported_and_never_replaced() -> void:
	var body := JSON.stringify(HllSaveSamples.player().to_dict())
	var newer := HllSaveSamples.envelope("player", body, HllSaveCodec.PLAYER_VERSION + 1)
	assert_int(_decode(newer).status).is_equal(STATUS.UNSUPPORTED)
	HllSaveSamples.write_bytes(PATH, newer)
	assert_int(HllSaveSamples.player().save(PATH)).is_equal(ERR_FILE_UNRECOGNIZED)
	assert_array(HllSaveSamples.read_bytes(PATH)).is_equal(newer)
	assert_str(HllPlayerData.load_or_default(PATH).display_name).is_equal(
		HllPlayerData.DEFAULT_NAME
	)


func test_a_file_of_the_other_kind_is_named_before_its_version_is_compared() -> void:
	assert_int(_decode(HllSaveSamples.encode_campaign()).status).is_equal(STATUS.WRONG_KIND)
	var campaign := HllSaveCodec.new().decode(HllSaveSamples.encode_player(), CAMPAIGN)
	assert_int(campaign.status).is_equal(STATUS.WRONG_KIND)


# --- migration from version 3 -------------------------------------------------------


func test_a_version_three_file_becomes_a_look_with_the_same_colours() -> void:
	var loaded := _decode(_fixture("player_v3_plain.json"))
	assert_int(loaded.status).is_equal(STATUS.OK)
	assert_bool(loaded.migrated).is_true()
	assert_int(loaded.version).is_equal(3)
	var player := HllPlayerData.from_dict(loaded.payload)
	assert_str(player.display_name).is_equal("Ana")
	assert_array(player.unlocked).is_equal([&"hat_party"])
	assert_int(player.look.colors[&"clothing"]).is_equal(3)
	assert_int(player.look.colors[&"skin"]).is_equal(2)
	assert_str(player.look.part_id(&"body")).is_equal("body_baby")
	assert_str(player.look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_bool(HllIdentityFixture.shipped().check(player.look).ok()).is_true()
	assert_bool(loaded.payload.has("onesie")).is_false()


func test_old_colour_numbers_past_a_palette_wrap_as_they_did_when_drawn() -> void:
	var loaded := _decode(_fixture("player_v3_wrapping.json"))
	assert_int(loaded.status).is_equal(STATUS.OK)
	var player := HllPlayerData.from_dict(loaded.payload)
	assert_int(player.look.colors[&"clothing"]).is_equal(15 % HllLookColors.count(&"clothing"))
	assert_int(player.look.colors[&"skin"]).is_equal(15 % HllLookColors.count(&"skin"))
	assert_array(player.unlocked).is_empty()


func test_a_version_three_file_missing_a_field_is_corrupt_not_defaulted() -> void:
	var loaded := _decode(_fixture("player_v3_missing_field.json"))
	assert_int(loaded.status).is_equal(STATUS.CORRUPT)
	assert_dict(loaded.payload).is_empty()


func test_a_version_three_file_with_a_bad_value_is_refused_after_migration() -> void:
	for body: String in [
		'{"name":"","onesie":1,"skin":1,"unlocked":[]}',
		'{"name":"Ok","onesie":"red","skin":1,"unlocked":[]}',
		'{"name":"Ok","onesie":1,"skin":1,"unlocked":["Bad Id"]}',
	]:
		var bytes := HllSaveSamples.envelope("player", body, 3)
		var loaded := _decode(bytes)
		(
			assert_bool(loaded.status in [STATUS.INVALID, STATUS.CORRUPT])
			. override_failure_message(body)
			. is_true()
		)
		assert_dict(loaded.payload).is_empty()


func test_the_game_reads_a_version_three_file_and_writes_version_four() -> void:
	HllSaveSamples.write_bytes(PATH, _fixture("player_v3_plain.json"))
	var player := HllPlayerData.load_or_default(PATH)
	assert_int(player.look.colors[&"clothing"]).is_equal(3)
	assert_int(player.save(PATH)).is_equal(OK)
	var again := HllPlayerData.load_result(PATH)
	assert_int(again.status).is_equal(STATUS.OK)
	assert_bool(again.migrated).is_false()
	assert_int(again.version).is_equal(HllSaveCodec.PLAYER_VERSION)
	assert_bool(HllPlayerData.from_dict(again.payload).look.equals(player.look)).is_true()
	# The version 3 file is kept as the backup.
	var backup := HllSaveStore.new().read(PATH + ".bak", PLAYER)
	assert_int(backup.status).is_equal(STATUS.OK)
	assert_int(backup.version).is_equal(3)


func test_migration_is_the_same_every_time() -> void:
	var first := _decode(_fixture("player_v3_wrapping.json")).payload
	for i in 5:
		assert_dict(_decode(_fixture("player_v3_wrapping.json")).payload).is_equal(first)


func test_damaged_version_three_bytes_never_crash_and_never_load_unsafe_data() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(8))
	var source := _fixture("player_v3_plain.json")
	for i in HllFuzz.env_iterations(200):
		var loaded := _decode(HllFuzz.mutate_bytes(rng, source))
		if loaded.ok():
			assert_str(HllSchema.validate(loaded.payload, HllSaveCodec.player_schema())).is_empty()
			var player := HllPlayerData.from_dict(loaded.payload)
			assert_bool(player.display_name.length() <= HllPlayerData.MAX_NAME_LENGTH).is_true()
		else:
			assert_dict(loaded.payload).is_empty()


# --- saving and restoring a look ----------------------------------------------------


func test_a_look_is_saved_and_restored_through_part_ids() -> void:
	var player := HllPlayerData.new()
	player.display_name = "Mina"
	player.look = (
		HllLook
		. default_look()
		. with_part(&"body", &"body_chunky")
		. with_part(&"face", &"face_scared")
		. with_part(&"hair", &"hair_tuft_3")
		. with_part(&"headwear", &"hat_bow")
		. with_color(&"skin", 3)
		. with_color(&"clothing", 6)
		. with_color(&"hair", 4)
	)
	assert_int(player.save(PATH)).is_equal(OK)
	var back := HllPlayerData.load_or_default(PATH)
	assert_str(back.display_name).is_equal("Mina")
	assert_bool(back.look.equals(player.look)).is_true()
	assert_bool(HllIdentityFixture.shipped().check(back.look).ok()).is_true()
	var text := FileAccess.get_file_as_string(PATH)
	for id in ["body_chunky", "face_scared", "hair_tuft_3", "hat_bow"]:
		assert_bool(text.contains(id)).is_true()


func test_a_saved_look_names_parts_not_file_order_or_art() -> void:
	var player := HllPlayerData.new()
	assert_int(player.save(PATH)).is_equal(OK)
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var payload: Dictionary = JSON.parse_string(envelope["payload"])
	assert_array(payload.keys()).contains_exactly_in_any_order(["name", "look", "unlocked"])
	assert_array(payload["look"].keys()).contains_exactly_in_any_order(["v", "parts", "colors"])
	assert_bool(envelope["payload"].contains("res://")).is_false()
	assert_bool(envelope["payload"].contains(".png")).is_false()


func test_a_saved_look_that_names_parts_this_build_lacks_is_kept_and_drawn_repaired() -> void:
	var player := HllPlayerData.new()
	player.look = (
		HllLook
		. default_look()
		. with_part(&"outfit", &"outfit_from_a_later_build")
		. with_part(&"hair", &"hair_from_a_later_build")
	)
	assert_int(player.save(PATH)).is_equal(OK)
	var back := HllPlayerData.load_or_default(PATH)
	assert_str(back.look.part_id(&"outfit")).is_equal("outfit_from_a_later_build")
	var composer := HllIdentityFixture.shipped()
	composer.warn = func(_message: String) -> void: pass
	var built := composer.build_safe(back.look)
	assert_str(built.plan.look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_str(built.plan.look.part_id(&"hair")).is_empty()
	# Drawing it did not rewrite what the player saved.
	assert_str(HllPlayerData.load_or_default(PATH).look.part_id(&"outfit")).is_equal(
		"outfit_from_a_later_build"
	)


func test_a_damaged_player_file_falls_back_to_the_backup_look() -> void:
	var first := HllPlayerData.new()
	first.look = HllLook.default_look().with_color(&"skin", 3)
	assert_int(first.save(PATH)).is_equal(OK)
	var second := HllPlayerData.new()
	second.look = HllLook.default_look().with_color(&"skin", 1)
	assert_int(second.save(PATH)).is_equal(OK)
	HllSaveSamples.write_bytes(PATH, "garbage".to_utf8_buffer())
	var loaded := HllPlayerData.load_result(PATH)
	assert_bool(loaded.recovered).is_true()
	assert_int(HllPlayerData.from_dict(loaded.payload).look.colors[&"skin"]).is_equal(3)


func test_a_missing_or_unreadable_player_file_gives_the_default_look() -> void:
	assert_bool(HllPlayerData.load_or_default(PATH).look.equals(HllLook.default_look())).is_true()
	HllSaveSamples.write_bytes(PATH, "{}".to_utf8_buffer())
	assert_bool(HllPlayerData.load_or_default(PATH).look.equals(HllLook.default_look())).is_true()


func test_the_schema_accepts_the_edges_of_a_look_and_refuses_what_is_past_them() -> void:
	var wire := HllLook.default_look().to_wire()
	var player := {"name": "N", "look": wire, "unlocked": []}
	assert_str(HllSchema.validate(player, HllSaveCodec.player_schema())).is_empty()
	for patch: Dictionary in [
		{"look": {"v": 1, "parts": {}, "colors": {"skin": 0, "clothing": 0, "hair": 16}}},
		{"look": {"v": 1, "parts": {"body": "x".repeat(65)}, "colors": wire["colors"]}},
		{"look": {"v": 1, "parts": {}, "colors": {"skin": 0, "clothing": 0}}},
		{"onesie": 1},
	]:
		var body := player.duplicate(true)
		body.merge(patch, true)
		assert_str(HllSchema.validate(body, HllSaveCodec.player_schema())).is_not_empty()
	var no_look := {"name": "N", "unlocked": []}
	assert_str(HllSchema.validate(no_look, HllSaveCodec.player_schema())).is_not_empty()


func test_the_host_campaign_save_holds_no_player_look() -> void:
	assert_bool(HllSaveSamples.payload().has("look")).is_false()
	assert_bool(HllSaveCodec.campaign_schema()["fields"].has("look")).is_false()
