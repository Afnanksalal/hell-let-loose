extends GdUnitTestSuite
## Narrative forgetting is kept apart from collections, cosmetics and saves (D083). Whatever
## is forgotten, nothing outside the memory tables and the chronicle's bookkeeping changes.

const SEED := 20260607
const SECTIONS: Array[String] = ["items", "household", "story", "progression", "legacy"]

var rules: HllMemoryRules
var state: CampaignState
var memory: HllMemory
var habits: HllMemory
var book: HllMemoryBook
var progress: HllCampaignProgress
var personal: HllPersonalProgress
var player: HllPlayerData


func before_test() -> void:
	rules = HllMemoryRules.load_default()
	state = CampaignState.new()
	state.set_q(&"cosmetic_hat_party", true)
	state.set_q(&"skin_unlocked_gold", true)
	state.set_q(&"suspicion", 12.0)
	state.log_event(&"choice", &"ep1_day_sock_trail", {"index": 0})
	memory = HllMemory.new()
	habits = HllMemory.new(HllLoopRules.habit_config())
	book = HllMemoryBook.new(rules, memory, habits)
	progress = HllCampaignProgress.new()
	for day in 6:
		progress.award(
			HllProgressData.make_reward_id(1, day + 1, &"night_battle", 1),
			&"night_battle",
			&"won",
			[&"ana"]
		)
	progress.buy_upgrade(&"wagon_hitch")
	personal = HllPersonalProgress.new()
	personal.apply_notice({"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": 9}})
	personal.buy_cosmetic(&"hat_party")
	player = HllPlayerData.new()
	player.unlock(&"hat_party")
	player.unlock(&"tantrum_wail")


func _payload() -> Dictionary:
	var payload := HllSave.payload_of(state, memory, habits, null, null, null, progress, null, book)
	payload["items"] = {"items": {"photo_1": {"kind": "photo", "place": "crib"}}}
	return HllSaveCodec.plain_data(payload) as Dictionary


func _outside_memory(payload: Dictionary) -> Dictionary:
	var kept: Dictionary = {}
	for section in SECTIONS:
		kept[section] = payload[section]
	var qualities: Dictionary = (payload["campaign"]["qualities"] as Dictionary).duplicate()
	for key: String in qualities.keys():
		if key.begins_with("mem_") or key == "age_days":
			qualities.erase(key)
	kept["qualities"] = qualities
	kept["journal"] = payload["campaign"]["journal"]
	kept["personal"] = personal.to_dict()
	kept["player"] = player.to_dict()
	return kept


func _learn_everything() -> void:
	var events: Array[Dictionary] = [
		HllMemoryEvents.from_journal_entry(
			{"day": 1, "kind": "choice", "id": "ep1_day_sock_trail", "data": {"index": 0}}, 1
		),
		HllMemoryEvents.from_battle_move(&"tantrum_wail", &"ana", 1, 1, 1),
		HllMemoryEvents.from_battle_result({"outcome": &"won"}, &"sock_monster", 1, 1),
		HllMemoryEvents.from_friendship(&"biscuit", 1, 1),
		HllMemoryEvents.from_household_verb(&"feed_dog", &"ana", 1, 1, 1),
	]
	for event in events:
		assert_bool(book.ingest(event, state).ok()).is_true()


func test_forgetting_everything_leaves_every_collection_and_save_section_untouched() -> void:
	_learn_everything()
	var before := _outside_memory(_payload())
	for day in 600:
		state.day_index += 1
		memory.end_day(state)
		habits.end_day(state)
		book.end_day(state)
	assert_int(memory.ids_forgotten().size()).is_equal(memory.entries.size())
	assert_int(habits.ids_forgotten().size()).is_equal(habits.entries.size())
	assert_dict(_outside_memory(_payload())).is_equal(before)


func test_the_unlock_of_a_forgotten_move_stays_in_the_collection() -> void:
	_learn_everything()
	for day in 600:
		state.day_index += 1
		memory.end_day(state)
	assert_bool(memory.is_remembered(&"tantrum_wail")).is_false()
	assert_bool(player.is_unlocked(&"tantrum_wail")).is_true()
	assert_bool(personal.owns_cosmetic(&"hat_party")).is_true()
	assert_bool(progress.owns_upgrade(&"wagon_hitch")).is_true()
	assert_bool(state.has_flag(&"cosmetic_hat_party")).is_true()


func test_the_forgotten_memory_is_still_a_record_the_finale_can_refer_to() -> void:
	_learn_everything()
	var count := book.records.size()
	for day in 600:
		state.day_index += 1
		memory.end_day(state)
		habits.end_day(state)
	assert_int(book.records.size()).is_equal(count)
	for ref in book.finale_references():
		assert_bool(ref["remembered"]).is_false()
		assert_bool(ref["cited"]).is_false()


func test_forgetting_writes_only_mem_and_age_qualities() -> void:
	_learn_everything()
	var before := state.qualities.duplicate()
	for day in 600:
		memory.end_day(state)
	for key: StringName in state.qualities:
		if before.has(key):
			if not String(key).begins_with("mem_") and key != HllMemory.AGE_QUALITY:
				assert_that(state.qualities[key]).is_equal(before[key])
		else:
			assert_bool(String(key).begins_with("mem_") or key == HllMemory.AGE_QUALITY).is_true()


func test_a_save_taken_after_forgetting_loads_with_every_collection_intact() -> void:
	_learn_everything()
	for day in 600:
		state.day_index += 1
		memory.end_day(state)
		habits.end_day(state)
	var path := "user://test_forgetting_save.json"
	var error := HllSave.save_game(
		state, memory, habits, path, null, null, null, progress, null, book
	)
	assert_int(error).is_equal(OK)
	var loaded := HllSave.load_game(path)
	HllSave.delete(path)
	(
		assert_bool((loaded["progression"] as HllCampaignProgress).owns_upgrade(&"wagon_hitch"))
		. is_true()
	)
	assert_bool((loaded["campaign"] as CampaignState).has_flag(&"cosmetic_hat_party")).is_true()
	assert_int((loaded["chronicle"] as HllMemoryBook).records.size()).is_equal(book.records.size())
	assert_array((loaded["memory"] as HllMemory).ids_forgotten()).is_not_empty()


func test_seeded_random_play_never_changes_anything_outside_memory() -> void:
	for round_index in HllFuzz.env_iterations(12):
		var seed_value := HllFuzz.env_seed(SEED) + round_index
		var rng := HllTestRng.new(seed_value)
		before_test()
		var before := _outside_memory(_payload())
		var moves: Array[StringName] = [
			&"tantrum_wail", &"binky_blast", &"nap_shield", &"cuddle_heal"
		]
		var friends: Array[StringName] = [&"biscuit", &"mom", &"dad"]
		var held: Array[StringName] = [&"photo", &"toy"]
		for day in rng.int_in(30, 400):
			state.day_index += 1
			for k in rng.int_in(0, 3):
				var roll := rng.int_in(0, 3)
				if roll == 0:
					book.ingest(
						HllMemoryEvents.from_battle_move(
							rng.pick(moves), &"ana", state.day_index, 1, k
						),
						state
					)
				elif roll == 1:
					book.ingest(
						HllMemoryEvents.from_friendship(rng.pick(friends), state.day_index, 1),
						state
					)
				elif roll == 2:
					var ids: Array = book.records.keys()
					if not ids.is_empty():
						book.recover(
							rng.pick(ids), held, "rec_%d_%d_%d" % [round_index, day, k], state
						)
				else:
					book.ingest(
						HllMemoryEvents.from_battle_result(
							{"outcome": &"won"}, &"mobile", state.day_index, 1
						),
						state
					)
			memory.end_day(state)
			habits.end_day(state)
			book.end_day(state)
		assert_dict(_outside_memory(_payload())).is_equal(before)
		for id: StringName in book.records:
			var strength := book.strength_of(id)
			assert_float(strength).is_between(0.0, 1.0)
