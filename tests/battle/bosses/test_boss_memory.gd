extends GdUnitTestSuite
## The `bosses` campaign section: round trip, refusal of bad data, caps and the
## favourites the bosses adapt to.

const SEED: int = 20261206
const ITERATIONS: int = 150


func _filled() -> HllBossMemory:
	var memory := HllBossMemory.new()
	memory.record_move_use(&"diaper_bomb", 5)
	memory.record_move_use(&"binky_blast", 2)
	memory.record_fight(&"vacuum_wraith", true, 7)
	memory.record_fight(&"vacuum_wraith", false, 12)
	memory.record_bark("boss.x.bark_open_0")
	memory.record_sequence(&"mash")
	return memory


func test_a_default_memory_is_empty_and_valid() -> void:
	var memory := HllBossMemory.default()
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
	assert_int(memory.total_fights()).is_equal(0)
	assert_array(memory.favourite_moves()).is_empty()


func test_the_section_round_trips_through_json() -> void:
	var memory := _filled()
	var text := JSON.stringify(memory.to_dict())
	var back := HllBossMemory.from_dict(JSON.parse_string(text))
	assert_object(back).is_not_null()
	assert_int(back.total_fights()).is_equal(2)
	assert_int(int(back.move_use["diaper_bomb"])).is_equal(5)
	assert_str(JSON.stringify(back.to_dict())).is_equal(text)


func test_fights_track_wins_losses_and_the_fastest_win() -> void:
	var memory := HllBossMemory.new()
	memory.record_fight(&"mirror_baby", true, 9)
	memory.record_fight(&"mirror_baby", true, 5)
	memory.record_fight(&"mirror_baby", false, 20)
	var row: Dictionary = memory.fights["mirror_baby"]
	assert_int(int(row["seen"])).is_equal(3)
	assert_int(int(row["won"])).is_equal(2)
	assert_int(int(row["lost"])).is_equal(1)
	assert_int(int(row["best_rounds"])).is_equal(5)
	assert_bool(memory.defeated(&"mirror_baby")).is_true()
	assert_bool(memory.defeated(&"vacuum_wraith")).is_false()
	assert_int(memory.fights_against(&"mirror_baby")).is_equal(3)


func test_favourites_come_most_used_first_with_ties_by_id() -> void:
	var memory := HllBossMemory.new()
	memory.record_move_use(&"teething_chomp", 3)
	memory.record_move_use(&"binky_blast", 3)
	memory.record_move_use(&"diaper_bomb", 9)
	assert_array(memory.favourite_moves(3)).is_equal(
		[&"diaper_bomb", &"binky_blast", &"teething_chomp"]
	)
	assert_array(memory.favourite_moves(1)).is_equal([&"diaper_bomb"])
	assert_array(memory.favourite_moves(0)).is_empty()
	assert_array(memory.favourite_moves(-4)).is_empty()


func test_bad_documents_are_refused_with_a_reason() -> void:
	var good := _filled().to_dict()
	var cases: Array[Variant] = [
		null,
		"text",
		[],
		{},
		{"version": 2},
		{"version": 1, "extra": 1},
		{"version": 1, "move_use": []},
		{"version": 1, "move_use": {"Bad Id": 1}},
		{"version": 1, "move_use": {"diaper_bomb": -1}},
		{"version": 1, "move_use": {"diaper_bomb": 2.5}},
		{"version": 1, "move_use": {"diaper_bomb": 99999999}},
		{"version": 1, "fights": {"vacuum_wraith": {"seen": "many"}}},
		{"version": 1, "fights": {"vacuum_wraith": {"unknown": 1}}},
		{"version": 1, "fights": {"UPPER": {}}},
		{"version": 1, "unlocks": {"room_closet": 5}},
		{"version": 1, "unlocks": {"Room Closet": "x"}},
		{"version": 1, "barks": {"k": "v"}},
	]
	for bad: Variant in cases:
		assert_str(HllBossMemory.problem_with(bad)).is_not_empty()
		assert_object(HllBossMemory.from_dict(bad)).is_null()
	assert_str(HllBossMemory.problem_with(good)).is_empty()


func test_too_many_entries_are_refused() -> void:
	var moves: Dictionary = {}
	for i in HllBossMemory.MAX_ENTRIES + 1:
		moves["move_%d" % i] = 1
	assert_str(HllBossMemory.problem_with({"version": 1, "move_use": moves})).contains("too many")


func test_a_refused_document_falls_back_to_a_fresh_memory() -> void:
	var memory := HllBossMemory.from_dict_or_default({"version": 99})
	assert_int(memory.total_fights()).is_equal(0)
	assert_dict(memory.move_use).is_empty()


func test_recording_stops_at_the_caps_without_breaking_the_save() -> void:
	var memory := HllBossMemory.new()
	for i in HllBossMemory.MAX_ENTRIES + 20:
		memory.record_move_use(StringName("move_%d" % i))
		memory.record_fight(StringName("boss_%d" % i), true, 3)
		memory.record_bark("bark.%d" % i)
	assert_int(memory.move_use.size()).is_equal(HllBossMemory.MAX_ENTRIES)
	assert_int(memory.fights.size()).is_equal(HllBossMemory.MAX_ENTRIES)
	assert_int(memory.barks.size()).is_equal(HllBossMemory.MAX_ENTRIES)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
	memory.record_move_use(&"move_0", 4)
	assert_int(int(memory.move_use["move_0"])).is_equal(5)


func test_counts_stop_at_the_largest_allowed_value() -> void:
	var memory := HllBossMemory.new()
	memory.record_move_use(&"diaper_bomb", HllBossMemory.MAX_COUNT)
	memory.record_move_use(&"diaper_bomb", 50)
	assert_int(int(memory.move_use["diaper_bomb"])).is_equal(HllBossMemory.MAX_COUNT)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
	memory.record_move_use(&"binky_blast", 0)
	memory.record_move_use(&"binky_blast", -3)
	assert_bool(memory.move_use.has("binky_blast")).is_false()


func test_a_very_long_bark_key_is_cut_so_the_save_stays_valid() -> void:
	var memory := HllBossMemory.new()
	memory.record_bark("k".repeat(300))
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
	assert_int(memory.barks.size()).is_equal(1)
	assert_int(String(memory.barks.keys()[0]).length()).is_equal(HllBossMemory.MAX_KEY)


func test_the_section_keeps_no_history_or_unlock_list_of_its_own() -> void:
	var keys: Array = _filled().to_dict().keys()
	assert_array(keys).not_contains(["novelty", "unlocks"])
	var old := _filled().to_dict()
	old["unlocks"] = {"room_closet": "story"}
	assert_str(HllBossMemory.problem_with(old)).is_not_empty()


func test_damaged_documents_never_load_into_a_bad_memory() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var source: Variant = JSON.parse_string(JSON.stringify(_filled().to_dict()))
	for i in HllFuzz.env_iterations(ITERATIONS):
		var mutated: Variant = HllFuzz.mutate_variant(rng, source, 0.2)
		var memory := HllBossMemory.from_dict(mutated)
		if memory != null:
			assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
			assert_str(HllBossMemory.problem_with(mutated)).is_empty()
		else:
			assert_str(HllBossMemory.problem_with(mutated)).is_not_empty()


func test_random_values_never_load() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED + 1))
	for i in HllFuzz.env_iterations(ITERATIONS):
		var value: Variant = HllFuzz.random_variant(rng)
		var memory := HllBossMemory.from_dict(value)
		if memory != null:
			assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
