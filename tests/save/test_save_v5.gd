extends GdUnitTestSuite
## Campaign save version 5, world layer (D210, D212): the `variety`, `world` and `reputation`
## sections. A version 4 file reaches it through one step that adds their defaults and keeps
## everything else; checkpoints carry the sections; the whole history fits the size caps.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const FIXTURE: String = "res://tests/progression/fixtures/campaign_v4.json"
const PATH := "user://test_save_v5.json"
const CHECKPOINT := "user://test_save_v5_checkpoint.json"


func after_test() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(CHECKPOINT)


func _v4() -> PackedByteArray:
	var bytes := FileAccess.get_file_as_bytes(FIXTURE)
	assert_int(bytes.size()).is_greater(0)
	return bytes


func _v4_payload() -> Dictionary:
	var outer := JSON.parse_string(_v4().get_string_from_utf8()) as Dictionary
	return HllSaveCodec.revive(JSON.parse_string(outer["payload"] as String))


func test_the_version_is_five_and_the_world_sections_are_required() -> void:
	assert_int(HllSaveCodec.CURRENT_VERSION).is_equal(5)
	var required: Array = HllSaveCodec.campaign_schema()["required"]
	for key in HllWorldSections.KEYS:
		assert_bool(required.has(key)).is_true()


func test_the_version_four_fixture_gains_every_version_five_section_and_keeps_the_rest() -> void:
	var loaded := HllSaveCodec.new().decode(_v4(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(4)
	assert_bool(loaded.migrated).is_true()
	var defaults: Dictionary = HllSaveCodec.revive(
		HllSaveCodec.plain_data(HllWorldSections.defaults())
	)
	for key in HllWorldSections.KEYS:
		assert_that(loaded.payload[key]).is_equal(defaults[key])
	var old := _v4_payload()
	for section: String in old:
		# The legacy's stage names become indexes (D222); everything else is untouched.
		if section != "legacy":
			assert_that(loaded.payload[section]).is_equal(old[section])
	# The one v4 to v5 step adds the life, world and battle sections, and nothing else (D230).
	var added: Array[String] = ["stages", "social", "gear"]
	added.append_array(HllWorldSections.KEYS)
	added.append_array(HllBattleSections.required_names())
	for key in added:
		assert_bool(old.has(key)).is_false()
		assert_bool(loaded.payload.has(key)).is_true()
	assert_int(loaded.payload.size()).is_equal(old.size() + added.size())


func test_the_migration_is_one_step_and_leaves_a_save_that_has_them_alone() -> void:
	var payload := _v4_payload()
	var step: Variant = HllSaveCodec._migrate_v4_to_v5(payload.duplicate(true))
	assert_bool(step is Dictionary).is_true()
	var marked := HllSaveSamples.payload()
	marked["world"]["day"] = 9
	var again: Dictionary = HllSaveCodec._migrate_v4_to_v5(marked.duplicate(true))
	assert_int(int(again["world"]["day"])).is_equal(9)
	# A file of another kind has no campaign and is passed through.
	assert_dict(HllSaveCodec._migrate_v4_to_v5({"name": "x"})).is_equal({"name": "x"})


func test_every_older_fixture_reaches_version_five() -> void:
	for name in ["campaign_v1.json", "campaign_v2.json", "campaign_v3.json"]:
		var bytes := FileAccess.get_file_as_bytes("res://tests/progression/fixtures/" + name)
		var loaded := HllSaveCodec.new().decode(bytes, CAMPAIGN)
		assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
		for key in HllWorldSections.KEYS:
			assert_bool(loaded.payload.has(key)).is_true()


func test_a_migrated_save_loads_into_a_world_and_is_written_back_as_five() -> void:
	HllSaveSamples.write_bytes(PATH, _v4())
	var loaded := HllSave.load_game(PATH)
	assert_bool(loaded.is_empty()).is_false()
	var front := HllWorldFront.new()
	var variety := HllVariety.new()
	front.begin(loaded["campaign"], variety, loaded["sections"])
	assert_int(front.world.world_seed).is_equal(
		(loaded["campaign"] as CampaignState).rng_seed & HllWorld.SEED_MASK
	)
	var payload := HllSave.payload_of(
		loaded["campaign"],
		loaded["memory"],
		loaded["habits"],
		null,
		null,
		loaded["story"],
		loaded["progression"],
		loaded["legacy"],
		loaded["chronicle"],
		front.state()
	)
	assert_int(HllSave.write_payload(payload, PATH)).is_equal(OK)
	var again := HllSave.load_result(PATH)
	assert_int(again.version).is_equal(5)
	assert_bool(again.migrated).is_false()


func test_damaged_world_sections_are_refused_with_a_reason() -> void:
	var mutations: Array[Callable] = [
		func(p: Dictionary) -> void: p["variety"]["novelty"] = "lots",
		func(p: Dictionary) -> void: p["variety"]["extra"] = 1,
		func(p: Dictionary) -> void: p["world"]["day"] = -1,
		func(p: Dictionary) -> void: p["world"]["memory"]["marks"] = "none",
		func(p: Dictionary) -> void: p["reputation"]["day"] = "today",
		func(p: Dictionary) -> void: p.erase("world"),
		func(p: Dictionary) -> void: p.erase("reputation"),
	]
	for mutate in mutations:
		var body := HllSaveSamples.payload()
		mutate.call(body)
		var encoded := HllSaveCodec.new().encode(CAMPAIGN, body)
		assert_bool(encoded.ok()).is_false()
		assert_str(encoded.error).is_not_empty()


## The longest history the novelty budget allows, with the longest keys, still fits the
## campaign save and one replication message, together with a busy world.
func test_the_save_fits_its_size_cap_with_a_full_novelty_history() -> void:
	var variety := HllVariety.new()
	var novelty := variety.novelty
	novelty.set_day(500)
	var kind_count := 0
	while novelty.total() < HllNovelty.MAX_TOTAL_KEYS:
		var kind := StringName("kind_%02d_%s" % [kind_count, "k".repeat(24)])
		for i in HllNovelty.MAX_KEYS_PER_KIND:
			if novelty.total() >= HllNovelty.MAX_TOTAL_KEYS:
				break
			var key := ("%05d_" % i) + "x".repeat(HllNovelty.MAX_KEY_LENGTH - 6)
			assert_bool(novelty.mark(kind, key)).is_true()
		kind_count += 1
	# The budget holds: one more key replaces an old one.
	assert_bool(novelty.mark(&"line", "one_more")).is_true()
	assert_int(novelty.total()).is_equal(HllNovelty.MAX_TOTAL_KEYS)
	var front := HllWorldFront.new()
	var campaign := HllSaveSamples.campaign()
	front.begin(campaign, variety)
	for day in 60:
		campaign.day_index = day
		assert_str(front.start_day(campaign, null)).is_empty()
	var state := front.state()
	var payload := HllSaveSamples.payload()
	payload.merge(state, true)
	var encoded := HllSaveCodec.new().encode(CAMPAIGN, payload)
	assert_bool(encoded.ok()).is_true()
	assert_int(encoded.text.to_utf8_buffer().size()).is_less(HllSaveCodec.MAX_CAMPAIGN_BYTES)
	assert_bool(HllNetCodec.fits(state, HllNetCodec.MAX_MESSAGE_BYTES)).is_true()
	# Read back, the history is whole.
	var loaded := HllSaveCodec.new().decode(encoded.text.to_utf8_buffer(), CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	var back := HllVariety.new()
	back.load_dict(loaded.payload["variety"])
	assert_int(back.novelty.total()).is_equal(HllNovelty.MAX_TOTAL_KEYS)


func test_a_history_over_the_budget_is_refused_by_its_check_and_cut_on_read() -> void:
	var seen: Dictionary = {}
	for k in 2:
		var table: Dictionary = {}
		for i in HllNovelty.MAX_KEYS_PER_KIND:
			table["key_%d" % i] = [1, 0]
		seen["kind_%d" % k] = table
	var data := {"version": HllNovelty.VERSION, "day": 0, "seen": seen}
	assert_str(HllNovelty.problem(data)).is_not_empty()
	assert_int(HllNovelty.from_dict(data).total()).is_equal(HllNovelty.MAX_TOTAL_KEYS)


func test_a_checkpoint_carries_the_world_sections() -> void:
	var data := {
		"campaign": HllSaveCodec.plain_data(HllSaveSamples.campaign().to_dict()),
		"phase": {"phase": 0, "day": 6, "running": false, "interrupted": false},
		"items": {"items": {}},
		"world": HllSaveCodec.plain_data(HllWorldSections.defaults()),
		"players": ["Ana"],
	}
	data["world"]["world"]["day"] = 6
	assert_int(HllCheckpoint.save(data, CHECKPOINT)).is_equal(OK)
	var loaded := HllCheckpoint.load_result(CHECKPOINT)
	assert_bool(loaded.ok()).is_true()
	assert_int(int(HllCheckpoint.world_of(loaded.payload)["world"]["day"])).is_equal(6)


func test_an_older_checkpoint_without_them_gives_a_campaign_that_has_not_played() -> void:
	var data := {
		"campaign": HllSaveCodec.plain_data(HllSaveSamples.campaign().to_dict()),
		"phase": {"phase": 0, "day": 6, "running": false, "interrupted": false},
		"items": {"items": {}},
		"players": ["Ana"],
	}
	assert_int(HllCheckpoint.save(data, CHECKPOINT)).is_equal(OK)
	var loaded := HllCheckpoint.load_result(CHECKPOINT)
	assert_bool(loaded.ok()).is_true()
	var world := HllCheckpoint.world_of(loaded.payload)
	assert_that(world).is_equal(HllWorldSections.defaults())


func test_a_checkpoint_with_a_damaged_world_section_is_refused() -> void:
	var data := {
		"campaign": HllSaveCodec.plain_data(HllSaveSamples.campaign().to_dict()),
		"phase": {"phase": 0, "day": 6, "running": false, "interrupted": false},
		"items": {"items": {}},
		"world": {"variety": {}, "world": {}, "reputation": {}},
		"players": ["Ana"],
	}
	assert_int(HllCheckpoint.save(data, CHECKPOINT)).is_not_equal(OK)


## Seeded fuzz: random damage to the three sections never loads a broken save and never
## raises; whatever the codec accepts builds a world layer.
func test_seeded_damage_to_the_world_sections_never_loads_a_broken_save() -> void:
	var rng := HllTestRng.new(5210)
	var codec := HllSaveCodec.new()
	for i in 120:
		var body := HllSaveCodec.plain_data(HllSaveSamples.payload()) as Dictionary
		var key: String = HllWorldSections.KEYS[rng.int_in(0, 2)]
		var section: Dictionary = body[key]
		var fields: Array = section.keys()
		var field: String = fields[rng.int_in(0, fields.size() - 1)]
		var junk: Array = [null, -1, "x", [], {}, 1.5, true, "a".repeat(300)]
		section[field] = junk[rng.int_in(0, junk.size() - 1)]
		var text := JSON.stringify(body)
		var loaded := codec.decode(HllSaveSamples.envelope("campaign", text), CAMPAIGN)
		if loaded.ok():
			var front := HllWorldFront.new()
			var objects := HllSave.from_payload(loaded.payload)
			front.begin(objects["campaign"], HllVariety.new(), objects["sections"])
			assert_object(front.world).is_not_null()
		else:
			assert_str(loaded.message).is_not_empty()
