# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The save format: envelope, checksum, versions, migration hook and schemas.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const PLAYER := HllSaveCodec.KIND_PLAYER


func _codec() -> HllSaveCodec:
	return HllSaveCodec.new()


func _mutated_payload(change: Callable) -> PackedByteArray:
	var body := HllSaveSamples.payload()
	change.call(body)
	return HllSaveSamples.envelope(
		"campaign", JSON.stringify(HllSaveCodec.plain_data(body), "", true)
	)


func _status_of(bytes: PackedByteArray, kind: StringName = CAMPAIGN) -> HllSaveCodec.Status:
	return _codec().decode(bytes, kind).status


# --- round trip --------------------------------------------------------------


func test_a_campaign_round_trips_through_the_codec() -> void:
	var loaded := _codec().decode(HllSaveSamples.encode_campaign(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(HllSaveCodec.CURRENT_VERSION)
	assert_bool(loaded.migrated).is_false()
	var back := HllSave.from_payload(loaded.payload)
	var state: CampaignState = back["campaign"]
	assert_int(state.day_index).is_equal(6)
	assert_int(state.rng_seed).is_equal(4000000123)
	assert_float(float(state.get_q(&"suspicion"))).is_equal(42.5)
	assert_int(int(state.get_q(&"clue_count"))).is_equal(3)
	assert_bool(state.has_flag(&"vase_broken")).is_true()
	assert_str(str(state.get_q(&"night_enemy"))).is_equal("haunted_mobile")
	assert_int(state.journal.size()).is_equal(2)
	assert_float((back["memory"] as HllMemory).strength_of(&"binky_blast")).is_equal_approx(
		0.7, 0.0001
	)
	assert_float((back["habits"] as HllMemory).strength_of(&"dog")).is_equal_approx(0.6, 0.0001)


func test_the_file_is_an_envelope_with_a_checksum_of_the_payload() -> void:
	var data: Dictionary = JSON.parse_string(
		HllSaveSamples.encode_campaign().get_string_from_utf8()
	)
	assert_str(data["format"]).is_equal("hll.save")
	assert_int(int(data["version"])).is_equal(HllSaveCodec.CURRENT_VERSION)
	assert_str(data["kind"]).is_equal("campaign")
	assert_str(data["sha256"]).is_equal((data["payload"] as String).sha256_text())


func test_encoding_is_deterministic() -> void:
	assert_array(HllSaveSamples.encode_campaign()).is_equal(HllSaveSamples.encode_campaign())


func test_a_player_file_round_trips() -> void:
	var loaded := _codec().decode(HllSaveSamples.encode_player(), PLAYER)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	var player := HllPlayerData.from_dict(loaded.payload)
	assert_str(player.display_name).is_equal("Ana")
	assert_str(player.look.signature()).is_equal(HllSaveSamples.player().look.signature())
	assert_str(player.look.part_id(&"headwear")).is_equal("hat_bow")
	assert_int(player.look.colors[&"clothing"]).is_equal(3)
	assert_int(player.look.colors[&"skin"]).is_equal(3)
	assert_array(player.unlocked).is_equal([&"hat_party", &"sock_stripe"])


# --- corrupt data ------------------------------------------------------------


func test_data_that_is_not_a_save_is_corrupt() -> void:
	for text: String in ["", "   ", "garbage", "[]", "42", "null", "{", '{"a":', "{}", '"text"']:
		assert_int(_status_of(text.to_utf8_buffer())).is_equal(HllSaveCodec.Status.CORRUPT)


func test_bytes_that_are_not_text_are_corrupt() -> void:
	var bytes := PackedByteArray([0xff, 0xfe, 0xfd, 0x00, 0x80])
	assert_int(_status_of(bytes)).is_equal(HllSaveCodec.Status.CORRUPT)


func test_a_truncated_file_is_corrupt() -> void:
	var bytes := HllSaveSamples.encode_campaign()
	for cut: int in [1, 10, bytes.size() / 2, bytes.size() - 1]:
		assert_int(_status_of(bytes.slice(0, cut))).is_equal(HllSaveCodec.Status.CORRUPT)


func test_a_changed_payload_fails_the_checksum() -> void:
	var text := HllSaveSamples.encode_campaign().get_string_from_utf8()
	var tampered := text.replace('day_index\\":6', 'day_index\\":7')
	assert_str(tampered).is_not_equal(text)
	var loaded := _codec().decode(tampered.to_utf8_buffer(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.CORRUPT)
	assert_str(loaded.message).contains("checksum")


func test_envelope_parts_must_be_present_and_of_the_right_type() -> void:
	var body := JSON.stringify(HllSaveSamples.payload())
	var good: Dictionary = JSON.parse_string(
		HllSaveSamples.envelope("campaign", body).get_string_from_utf8()
	)
	for key: String in good:
		var missing := good.duplicate()
		missing.erase(key)
		assert_int(_status_of(JSON.stringify(missing).to_utf8_buffer())).is_not_equal(
			HllSaveCodec.Status.OK
		)
	for patch: Dictionary in [
		{"format": "other"},
		{"format": 1},
		{"version": "2"},
		{"version": null},
		{"kind": 5},
		{"sha256": 5},
		{"payload": {"campaign": {}}},
		{"payload": "not json"},
		{"payload": "[]"},
	]:
		var broken := good.duplicate()
		broken.merge(patch, true)
		assert_int(_status_of(JSON.stringify(broken).to_utf8_buffer())).is_not_equal(
			HllSaveCodec.Status.OK
		)


func test_a_checksum_is_compared_without_regard_to_case() -> void:
	var body := JSON.stringify(HllSaveCodec.plain_data(HllSaveSamples.payload()), "", true)
	var upper := HllSaveSamples.envelope("campaign", body, 2, body.sha256_text().to_upper())
	assert_int(_status_of(upper)).is_equal(HllSaveCodec.Status.OK)


# --- versions ----------------------------------------------------------------


func test_a_newer_version_is_unsupported_and_says_so() -> void:
	var body := JSON.stringify(HllSaveSamples.payload())
	var bytes := HllSaveSamples.envelope("campaign", body, HllSaveCodec.CURRENT_VERSION + 1)
	var loaded := _codec().decode(bytes, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.UNSUPPORTED)
	assert_str(loaded.message).contains("newer")
	assert_int(loaded.version).is_equal(HllSaveCodec.CURRENT_VERSION + 1)


func test_a_newer_legacy_style_file_is_unsupported_too() -> void:
	var bytes := JSON.stringify({"version": 99, "campaign": {}}).to_utf8_buffer()
	assert_int(_status_of(bytes)).is_equal(HllSaveCodec.Status.UNSUPPORTED)


func test_version_zero_negative_or_unknown_is_not_accepted() -> void:
	var body := JSON.stringify(HllSaveSamples.payload())
	for version: int in [0, -1, -999]:
		assert_int(_status_of(HllSaveSamples.envelope("campaign", body, version))).is_equal(
			HllSaveCodec.Status.UNSUPPORTED
		)
	for version: int in [0, 7, -1]:
		var bytes := JSON.stringify({"version": version, "campaign": {}}).to_utf8_buffer()
		assert_int(_status_of(bytes)).is_not_equal(HllSaveCodec.Status.OK)


func test_a_version_one_save_is_migrated_and_gains_an_empty_ledger() -> void:
	var loaded := _codec().decode(HllSaveSamples.legacy_v1_bytes(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_true()
	assert_int(loaded.version).is_equal(1)
	assert_dict(loaded.payload["items"]).is_equal({"items": {}})
	var back := HllSave.from_payload(loaded.payload)
	assert_int((back["campaign"] as CampaignState).day_index).is_equal(6)


func test_a_version_one_save_with_bad_data_is_still_rejected() -> void:
	var body := HllSaveSamples.payload()
	body.erase("items")
	body["version"] = 1
	body["campaign"]["day_index"] = -4
	var bytes := JSON.stringify(HllSaveCodec.plain_data(body)).to_utf8_buffer()
	assert_int(_status_of(bytes)).is_equal(HllSaveCodec.Status.INVALID)
	assert_int(_status_of(JSON.stringify({"version": 1}).to_utf8_buffer())).is_equal(
		HllSaveCodec.Status.CORRUPT
	)


func test_a_player_save_cannot_be_a_version_one_file() -> void:
	assert_int(_status_of(HllSaveSamples.legacy_v1_bytes(), PLAYER)).is_equal(
		HllSaveCodec.Status.WRONG_KIND
	)


# --- migration hook ----------------------------------------------------------


func _next_codec() -> HllSaveCodec:
	var codec := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	codec.register_migration(
		HllSaveCodec.CURRENT_VERSION,
		func(payload: Dictionary) -> Variant:
			payload["nickname"] = "Baby"
			return payload
	)
	var schema := HllSaveCodec.campaign_schema()
	schema["fields"]["nickname"] = {"type": "string", "max": 24}
	schema["required"].append("nickname")
	codec.set_schema(CAMPAIGN, schema)
	return codec


func test_the_hook_upgrades_an_old_save_step_by_step() -> void:
	var codec := _next_codec()
	var loaded := codec.decode(HllSaveSamples.encode_campaign(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.migrated).is_true()
	assert_str(loaded.payload["nickname"]).is_equal("Baby")
	var from_v1 := codec.decode(HllSaveSamples.legacy_v1_bytes(), CAMPAIGN)
	assert_int(from_v1.status).is_equal(HllSaveCodec.Status.OK)
	assert_str(from_v1.payload["nickname"]).is_equal("Baby")
	assert_dict(from_v1.payload["items"]).is_equal({"items": {}})


func test_a_codec_of_the_new_version_writes_the_new_version() -> void:
	var codec := _next_codec()
	var body := HllSaveSamples.payload()
	body["nickname"] = "Binky"
	var encoded := codec.encode(CAMPAIGN, body)
	assert_bool(encoded.ok()).is_true()
	var again := codec.decode(encoded.text.to_utf8_buffer(), CAMPAIGN)
	assert_int(again.version).is_equal(HllSaveCodec.CURRENT_VERSION + 1)
	assert_bool(again.migrated).is_false()
	# The shipped codec must refuse what the next version wrote.
	assert_int(_status_of(encoded.text.to_utf8_buffer())).is_equal(HllSaveCodec.Status.UNSUPPORTED)


func test_a_step_that_fails_makes_the_save_corrupt() -> void:
	var codec := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	codec.register_migration(
		HllSaveCodec.CURRENT_VERSION, func(_payload: Dictionary) -> Variant: return null
	)
	assert_int(codec.decode(HllSaveSamples.encode_campaign(), CAMPAIGN).status).is_equal(
		HllSaveCodec.Status.CORRUPT
	)


func test_a_missing_step_makes_the_save_unsupported() -> void:
	var codec := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	var loaded := codec.decode(HllSaveSamples.encode_campaign(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.UNSUPPORTED)
	assert_str(loaded.message).contains("upgrade")


func test_a_step_that_returns_data_the_schema_refuses_is_invalid() -> void:
	var codec := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	codec.register_migration(
		HllSaveCodec.CURRENT_VERSION,
		func(payload: Dictionary) -> Variant:
			payload["surprise"] = 1
			return payload
	)
	assert_int(codec.decode(HllSaveSamples.encode_campaign(), CAMPAIGN).status).is_equal(
		HllSaveCodec.Status.INVALID
	)


func test_a_step_receives_a_copy_so_it_cannot_change_the_input() -> void:
	var seen: Array = []
	var codec := HllSaveCodec.new(HllSaveCodec.CURRENT_VERSION + 1)
	codec.register_migration(
		HllSaveCodec.CURRENT_VERSION,
		func(payload: Dictionary) -> Variant:
			seen.append(payload)
			return null
	)
	var raw := HllSaveSamples.encode_campaign()
	codec.decode(raw, CAMPAIGN)
	codec.decode(raw, CAMPAIGN)
	assert_int(seen.size()).is_equal(2)
	assert_bool(is_same(seen[0], seen[1])).is_false()


# --- kinds -------------------------------------------------------------------


func test_a_file_of_the_other_kind_is_refused_both_ways() -> void:
	assert_int(_status_of(HllSaveSamples.encode_player(), CAMPAIGN)).is_equal(
		HllSaveCodec.Status.WRONG_KIND
	)
	assert_int(_status_of(HllSaveSamples.encode_campaign(), PLAYER)).is_equal(
		HllSaveCodec.Status.WRONG_KIND
	)


func test_an_unknown_kind_is_refused() -> void:
	assert_int(_status_of(HllSaveSamples.encode_campaign(), &"settings")).is_equal(
		HllSaveCodec.Status.INVALID
	)
	assert_bool(_codec().encode(&"settings", {}).ok()).is_false()


func test_campaign_data_cannot_hide_in_a_player_file_or_the_reverse() -> void:
	var player_body := HllSaveSamples.player().to_dict()
	player_body["campaign"] = HllSaveSamples.payload()["campaign"]
	assert_bool(_codec().encode(PLAYER, player_body).ok()).is_false()
	var campaign_body := HllSaveSamples.payload()
	campaign_body["player"] = HllSaveSamples.player().to_dict()
	assert_bool(_codec().encode(CAMPAIGN, campaign_body).ok()).is_false()
	(
		assert_int(_status_of(_mutated_payload(func(b: Dictionary) -> void: b["player"] = {})))
		. is_equal(HllSaveCodec.Status.INVALID)
	)


# --- size --------------------------------------------------------------------


func test_a_file_over_the_cap_is_refused_before_it_is_parsed() -> void:
	var big := PackedByteArray()
	big.resize(HllSaveCodec.MAX_CAMPAIGN_BYTES + 1)
	assert_int(_status_of(big)).is_equal(HllSaveCodec.Status.TOO_LARGE)
	var player_big := PackedByteArray()
	player_big.resize(HllSaveCodec.MAX_PLAYER_BYTES + 1)
	assert_int(_status_of(player_big, PLAYER)).is_equal(HllSaveCodec.Status.TOO_LARGE)


func test_a_save_that_would_exceed_the_cap_is_not_written() -> void:
	var body := HllSaveSamples.payload()
	var qualities: Dictionary = body["campaign"]["qualities"]
	var page: Array = []
	for i in 128:
		page.append("x".repeat(512))
	for i in 80:
		qualities["bulk_%d" % i] = page.duplicate()
	var encoded := _codec().encode(CAMPAIGN, body)
	assert_bool(encoded.ok()).is_false()
	assert_str(encoded.error).contains("larger")
	assert_str(encoded.text).is_empty()


# --- schema ------------------------------------------------------------------


func test_every_field_has_limits() -> void:
	var cases: Array[String] = [
		"negative day",
		"day too far",
		"fractional day",
		"text day",
		"seed text",
		"qualities list",
		"quality object value deep",
		"quality long text",
		"quality key long",
		"journal not list",
		"journal entry text",
		"journal missing id",
		"journal extra",
		"journal day",
		"memory strength high",
		"memory strength low",
		"memory strength text",
		"memory entry list",
		"memory entries list",
		"memory extra",
		"habits missing",
		"items missing",
		"items bad kind",
		"items long place",
		"extra top level",
	]
	for label in cases:
		var body := HllSaveSamples.payload()
		_damage(label, body)
		var bytes := HllSaveSamples.envelope(
			"campaign", JSON.stringify(HllSaveCodec.plain_data(body), "", true)
		)
		var loaded := _codec().decode(bytes, CAMPAIGN)
		assert_int(loaded.status).override_failure_message("%s was accepted" % label).is_equal(
			HllSaveCodec.Status.INVALID
		)
		assert_str(loaded.message).is_not_empty()
		assert_dict(loaded.payload).is_empty()


func test_the_player_file_has_limits_too() -> void:
	var cases: Array[Dictionary] = [
		{"name": ""},
		{"name": "n".repeat(25)},
		{"name": 5},
		{"onesie": 1},
		{"look": 5},
		{"look": {}},
		{"look": {"v": 2, "parts": {}, "colors": {"skin": 0, "clothing": 0, "hair": 0}}},
		{
			"look":
			{"v": 1, "parts": {"body": "Bad Id"}, "colors": {"skin": 0, "clothing": 0, "hair": 0}}
		},
		{"look": {"v": 1, "parts": {}, "colors": {"skin": -1, "clothing": 0, "hair": 0}}},
		{"look": {"v": 1, "parts": {}, "colors": {"skin": 16, "clothing": 0, "hair": 0}}},
		{"look": {"v": 1, "parts": {}, "colors": {"skin": 1.5, "clothing": 0, "hair": 0}}},
		{"unlocked": "all"},
		{"unlocked": ["Bad Id"]},
		{"unlocked": [5]},
		{"extra": true},
	]
	for patch in cases:
		var body := HllSaveSamples.player().to_dict()
		body.merge(patch, true)
		(
			assert_bool(_codec().encode(PLAYER, body).ok())
			. override_failure_message(str(patch))
			. is_false()
		)


func test_encoding_refuses_values_that_json_cannot_hold() -> void:
	for bad: Variant in [NAN, INF, -INF, Vector2(1, 2), Callable(), RID()]:
		var body := HllSaveSamples.payload()
		body["campaign"]["qualities"]["x"] = bad
		(
			assert_bool(_codec().encode(CAMPAIGN, body).ok())
			. override_failure_message(str(bad))
			. is_false()
		)


func test_keys_and_values_that_are_string_names_are_written_as_text() -> void:
	var body := HllSaveSamples.payload()
	body["campaign"]["qualities"][&"mood"] = &"cheerful"
	var loaded := _codec().decode(_codec().encode(CAMPAIGN, body).text.to_utf8_buffer(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_str(loaded.payload["campaign"]["qualities"]["mood"]).is_equal("cheerful")


# --- schema engine -----------------------------------------------------------


func test_the_schema_engine_names_the_path_of_a_problem() -> void:
	var spec := {
		"type": "dict",
		"strict": true,
		"required": ["a"],
		"fields": {"a": {"type": "array", "items": {"type": "int", "min": 0, "max": 5}, "max": 3}},
	}
	assert_str(HllSchema.validate({"a": [1, 2]}, spec)).is_empty()
	assert_str(HllSchema.validate({"a": [1, 9]}, spec)).is_equal("$.a[1]: must be at most 5")
	assert_str(HllSchema.validate({"a": [1, 2, 3, 4]}, spec)).contains("too long")
	assert_str(HllSchema.validate({}, spec)).is_equal("$.a: is required")
	assert_str(HllSchema.validate({"a": [], "b": 1}, spec)).contains("not allowed")
	assert_str(HllSchema.validate({"a": [2.0]}, spec)).is_empty()
	assert_str(HllSchema.validate({"a": [2.5]}, spec)).contains("whole number")
	assert_str(HllSchema.validate({"a": [1.0e300]}, spec)).contains("whole number")
	assert_str(HllSchema.validate(5, spec)).contains("object")
	assert_str(HllSchema.validate({}, {"type": "mystery"})).contains("no valid type")


func test_plain_values_are_bounded_in_depth_size_and_kind() -> void:
	var spec := {"type": "value", "max_depth": 2, "max_items": 3, "max_string": 4}
	assert_str(HllSchema.validate([1, [2]], spec)).is_empty()
	assert_str(HllSchema.validate([[[1]]], spec)).contains("deeply")
	assert_str(HllSchema.validate([1, 2, 3, 4], spec)).contains("too long")
	assert_str(HllSchema.validate("abcde", spec)).contains("too long")
	assert_str(HllSchema.validate(null, spec)).contains("not plain")
	assert_str(HllSchema.validate(NAN, spec)).contains("finite")
	assert_str(HllSchema.validate({5: 1}, spec)).contains("keys")
	assert_str(HllSchema.validate(Vector2.ONE, spec)).contains("not plain")


## Breaks one field of a save body the way the case `label` names.
func _damage(label: String, b: Dictionary) -> void:
	match label:
		"negative day":
			b["campaign"]["day_index"] = -1
		"day too far":
			b["campaign"]["day_index"] = HllSaveCodec.MAX_DAY + 1
		"fractional day":
			b["campaign"]["day_index"] = 1.5
		"text day":
			b["campaign"]["day_index"] = "3"
		"seed text":
			b["campaign"]["rng_seed"] = "x"
		"qualities list":
			b["campaign"]["qualities"] = []
		"quality object value deep":
			b["campaign"]["qualities"]["x"] = {"a": {"b": {"c": {"d": {"e": 1}}}}}
		"quality long text":
			b["campaign"]["qualities"]["x"] = "y".repeat(600)
		"quality key long":
			b["campaign"]["qualities"]["k".repeat(65)] = 1
		"journal not list":
			b["campaign"]["journal"] = {}
		"journal entry text":
			b["campaign"]["journal"] = ["x"]
		"journal missing id":
			b["campaign"]["journal"] = [{"day": 0, "kind": "a"}]
		"journal extra":
			b["campaign"]["journal"][0]["extra"] = 1
		"journal day":
			b["campaign"]["journal"][0]["day"] = -3
		"memory strength high":
			b["memory"]["entries"]["binky_blast"]["strength"] = 1.5
		"memory strength low":
			b["memory"]["entries"]["binky_blast"]["strength"] = -0.1
		"memory strength text":
			b["memory"]["entries"]["binky_blast"]["strength"] = "1"
		"memory entry list":
			b["memory"]["entries"]["binky_blast"] = []
		"memory entries list":
			b["memory"]["entries"] = []
		"memory extra":
			b["memory"]["secret"] = 1
		"habits missing":
			b.erase("habits")
		"items missing":
			b.erase("items")
		"items bad kind":
			b["items"]["items"]["a"] = {"kind": "Bad Kind", "place": "gone"}
		"items long place":
			b["items"]["items"]["a"] = {"kind": "toy", "place": "p".repeat(90)}
		"extra top level":
			b["extra"] = 1


func test_only_well_formed_utf8_is_text() -> void:
	var good: Array[PackedByteArray] = [
		PackedByteArray(),
		"plain {}".to_utf8_buffer(),
		"Grüße, 🍼 und ☕".to_utf8_buffer(),
		PackedByteArray([0xf4, 0x8f, 0xbf, 0xbf]),
	]
	for bytes in good:
		assert_bool(HllSaveCodec.is_utf8(bytes)).override_failure_message(str(bytes)).is_true()
	var bad: Array[PackedByteArray] = [
		PackedByteArray([0x80]),
		PackedByteArray([0xc0, 0xaf]),
		PackedByteArray([0xc3]),
		PackedByteArray([0xe0, 0x80, 0xaf]),
		PackedByteArray([0xed, 0xa0, 0x80]),
		PackedByteArray([0xf4, 0x90, 0x80, 0x80]),
		PackedByteArray([0xf5, 0x9f, 0x61]),
		PackedByteArray([0x7b, 0xe2, 0x82, 0x7d]),
	]
	for bytes in bad:
		assert_bool(HllSaveCodec.is_utf8(bytes)).override_failure_message(str(bytes)).is_false()


func test_a_file_that_is_not_utf8_is_corrupt() -> void:
	var codec := HllSaveCodec.new()
	var bytes := '{"format": "x"}'.to_utf8_buffer()
	bytes[3] = 0xff
	var loaded := codec.decode(bytes, HllSaveCodec.KIND_CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.CORRUPT)
	assert_str(loaded.message).is_equal("file is not text")
