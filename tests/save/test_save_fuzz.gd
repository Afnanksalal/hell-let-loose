extends GdUnitTestSuite
## Fuzzing save loading. Whatever bytes arrive, loading must return a status, never
## crash, and anything it accepts must be safe to build the game from.

const SEED := 424242
## A campaign body with one quality written as raw text, to test what the reader accepts.
const NUMBER_BODY: String = (
	'{"campaign": {"qualities": {"x": %s}, "journal": [], "rng_seed": 1, "day_index": 0}, '
	+ '"memory": {"entries": {}}, "habits": {"entries": {}}, "items": {"items": {}}}'
)
const ROUNDS := 600

var _rng: RandomNumberGenerator
var _codec: HllSaveCodec


func before_test() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.seed = SEED
	_codec = HllSaveCodec.new()


## A loaded payload must pass the schema again and build the live objects.
func _assert_safe(loaded: HllSaveCodec.Loaded, kind: StringName) -> void:
	assert_bool(loaded.status in HllSaveCodec.Status.values()).is_true()
	if not loaded.ok():
		assert_dict(loaded.payload).is_empty()
		assert_str(loaded.message).is_not_empty()
		return
	if kind == HllSaveCodec.KIND_CAMPAIGN:
		assert_str(HllSchema.validate(loaded.payload, HllSaveCodec.campaign_schema())).is_empty()
		var built := HllSave.from_payload(loaded.payload)
		var state: CampaignState = built["campaign"]
		assert_bool(state.day_index >= 0 and state.day_index <= HllSaveCodec.MAX_DAY).is_true()
		for id: StringName in (built["memory"] as HllMemory).entries:
			var strength := (built["memory"] as HllMemory).strength_of(id)
			assert_bool(strength >= 0.0 and strength <= 1.0).is_true()
	else:
		assert_str(HllSchema.validate(loaded.payload, HllSaveCodec.player_schema())).is_empty()
		var player := HllPlayerData.from_dict(loaded.payload)
		assert_bool(player.display_name.length() <= HllPlayerData.MAX_NAME_LENGTH).is_true()


func _mutate(source: PackedByteArray) -> PackedByteArray:
	var bytes := source.duplicate()
	if bytes.is_empty():
		return bytes
	match _rng.randi() % 7:
		0:  # flip bits
			for i in 1 + _rng.randi() % 8:
				bytes[_rng.randi() % bytes.size()] ^= 1 << (_rng.randi() % 8)
		1:  # overwrite bytes
			for i in 1 + _rng.randi() % 8:
				bytes[_rng.randi() % bytes.size()] = _rng.randi() % 256
		2:  # truncate
			bytes = bytes.slice(0, _rng.randi() % bytes.size())
		3:  # delete a range
			var from := _rng.randi() % bytes.size()
			var length := 1 + _rng.randi() % 64
			bytes = bytes.slice(0, from) + bytes.slice(mini(from + length, bytes.size()))
		4:  # insert random bytes
			var at := _rng.randi() % bytes.size()
			var extra := PackedByteArray()
			for i in 1 + _rng.randi() % 32:
				extra.append(_rng.randi() % 256)
			bytes = bytes.slice(0, at) + extra + bytes.slice(at)
		5:  # repeat a range
			var from := _rng.randi() % bytes.size()
			var piece := bytes.slice(from, mini(from + 1 + _rng.randi() % 128, bytes.size()))
			bytes = bytes.slice(0, from) + piece + piece + bytes.slice(from)
		6:  # swap two ranges
			var a := _rng.randi() % bytes.size()
			var b := _rng.randi() % bytes.size()
			var tmp := bytes[a]
			bytes[a] = bytes[b]
			bytes[b] = tmp
	return bytes


func _seen_after(source: PackedByteArray, kind: StringName) -> Dictionary:
	var seen: Dictionary = {}
	for round in ROUNDS:
		var mutated := _mutate(source)
		var loaded := _codec.decode(mutated, kind)
		_assert_safe(loaded, kind)
		seen[loaded.status] = int(seen.get(loaded.status, 0)) + 1
	return seen


# --- byte level --------------------------------------------------------------


func test_mutated_campaign_files_never_crash_or_load_unsafe_data() -> void:
	var seen := _seen_after(HllSaveSamples.encode_campaign(), HllSaveCodec.KIND_CAMPAIGN)
	assert_bool(seen.has(HllSaveCodec.Status.CORRUPT)).is_true()


func test_mutated_player_files_never_crash_or_load_unsafe_data() -> void:
	var seen := _seen_after(HllSaveSamples.encode_player(), HllSaveCodec.KIND_PLAYER)
	assert_bool(seen.has(HllSaveCodec.Status.CORRUPT)).is_true()


func test_mutated_version_one_files_never_crash_or_load_unsafe_data() -> void:
	_seen_after(HllSaveSamples.legacy_v1_bytes(), HllSaveCodec.KIND_CAMPAIGN)


func test_random_bytes_are_never_a_save() -> void:
	for round in ROUNDS:
		var bytes := PackedByteArray()
		for i in _rng.randi() % 600:
			bytes.append(_rng.randi() % 256)
		var loaded := _codec.decode(bytes, HllSaveCodec.KIND_CAMPAIGN)
		assert_bool(loaded.ok()).is_false()
		_assert_safe(loaded, HllSaveCodec.KIND_CAMPAIGN)


func test_random_text_that_looks_like_json_is_never_a_save() -> void:
	var pieces := [
		"{",
		"}",
		"[",
		"]",
		":",
		",",
		'"format"',
		'"hll.save"',
		'"version"',
		"2",
		"1",
		"null",
		"true",
		'"payload"',
		'"kind"',
		'"campaign"',
		'"sha256"',
		"0",
		"-1",
		"1e999",
		'"',
		"\\"
	]
	for round in ROUNDS:
		var text := ""
		for i in 1 + _rng.randi() % 40:
			text += pieces[_rng.randi() % pieces.size()]
		var loaded := _codec.decode(text.to_utf8_buffer(), HllSaveCodec.KIND_CAMPAIGN)
		assert_bool(loaded.ok()).is_false()
		_assert_safe(loaded, HllSaveCodec.KIND_CAMPAIGN)


# --- structure level ---------------------------------------------------------


func _random_value(depth: int) -> Variant:
	var pick := _rng.randi() % (7 if depth > 0 else 5)
	var value: Variant = null
	match pick:
		0:
			value = _rng.randi_range(-1000000, 1000000)
		1:
			value = _rng.randf_range(-1.0e6, 1.0e6)
		2:
			value = "s".repeat(_rng.randi() % 80)
		3:
			value = _rng.randi() % 2 == 0
		5:
			var list: Array = []
			for i in _rng.randi() % 6:
				list.append(_random_value(depth - 1))
			value = list
		6:
			var data: Dictionary = {}
			for i in _rng.randi() % 6:
				data["k%d" % (_rng.randi() % 8)] = _random_value(depth - 1)
			value = data
	return value


## A real payload with one random part replaced by random data, wrapped with a valid
## checksum so the schema is what has to catch it.
func test_a_valid_envelope_around_wrong_data_is_caught_by_the_schema() -> void:
	var invalid := 0
	for round in ROUNDS:
		var body := HllSaveSamples.payload()
		var parts := ["campaign", "memory", "habits", "items"]
		var part: String = parts[_rng.randi() % parts.size()]
		if _rng.randi() % 3 == 0:
			body[part] = _random_value(4)
		else:
			var inner: Variant = body[part]
			if inner is Dictionary and not (inner as Dictionary).is_empty():
				var keys: Array = (inner as Dictionary).keys()
				(inner as Dictionary)[keys[_rng.randi() % keys.size()]] = _random_value(3)
		var text := JSON.stringify(HllSaveCodec.plain_data(body), "", true)
		var loaded := _codec.decode(
			HllSaveSamples.envelope("campaign", text), HllSaveCodec.KIND_CAMPAIGN
		)
		_assert_safe(loaded, HllSaveCodec.KIND_CAMPAIGN)
		if loaded.status == HllSaveCodec.Status.INVALID:
			invalid += 1
	assert_int(invalid).is_greater(ROUNDS / 3)


func test_deeply_nested_data_is_refused_without_a_crash() -> void:
	for depth: int in [10, 100, 600, 5000]:
		var nested := "1"
		for i in depth:
			nested = "[" + nested + "]"
		var text := '{"campaign": %s, "memory": {}, "habits": {}, "items": {}}' % nested
		var loaded := _codec.decode(
			HllSaveSamples.envelope("campaign", text), HllSaveCodec.KIND_CAMPAIGN
		)
		assert_bool(loaded.ok()).is_false()


func test_extreme_numbers_are_refused_or_kept_in_range() -> void:
	var extremes: Array = [
		1.0e308, -1.0e308, 1.0e-320, 9007199254740993.0, 1.0e15, -0.0, 0.1, 4294967296.0
	]
	for number: float in extremes:
		var body := HllSaveSamples.payload()
		body["campaign"]["day_index"] = number
		body["campaign"]["rng_seed"] = number
		body["memory"]["entries"]["binky_blast"]["strength"] = number
		var text := JSON.stringify(HllSaveCodec.plain_data(body), "", true)
		var loaded := _codec.decode(
			HllSaveSamples.envelope("campaign", text), HllSaveCodec.KIND_CAMPAIGN
		)
		_assert_safe(loaded, HllSaveCodec.KIND_CAMPAIGN)


func test_literal_non_numbers_in_text_are_refused() -> void:
	# The JSON reader is lenient about "01", "+1" and ".5"; those are plain numbers once read.
	for token: String in ["01", "+1", ".5"]:
		var number_text := NUMBER_BODY % token
		var lenient := _codec.decode(
			HllSaveSamples.envelope("campaign", number_text), HllSaveCodec.KIND_CAMPAIGN
		)
		_assert_safe(lenient, HllSaveCodec.KIND_CAMPAIGN)
	for token: String in ["NaN", "Infinity", "-Infinity", "1e999", "-1e999", "0x10"]:
		var text := NUMBER_BODY % token
		var loaded := _codec.decode(
			HllSaveSamples.envelope("campaign", text), HllSaveCodec.KIND_CAMPAIGN
		)
		_assert_safe(loaded, HllSaveCodec.KIND_CAMPAIGN)
		assert_bool(loaded.ok()).override_failure_message(token).is_false()


# --- files -------------------------------------------------------------------


func test_a_store_never_returns_unsafe_data_from_mutated_files() -> void:
	var path := "user://test_fuzz/save.json"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var store := HllSaveStore.new()
	var source := HllSaveSamples.encode_campaign()
	for round in 120:
		HllSaveStore.delete(path)
		HllSaveSamples.write_bytes(path, _mutate(source))
		if round % 3 == 0:
			HllSaveSamples.write_bytes(path + HllSaveStore.BACKUP_SUFFIX, _mutate(source))
		if round % 5 == 0:
			HllSaveSamples.write_bytes(path + HllSaveStore.TEMP_SUFFIX, _mutate(source))
		_assert_safe(store.read(path, HllSaveCodec.KIND_CAMPAIGN), HllSaveCodec.KIND_CAMPAIGN)
	HllSaveStore.delete(path)
