extends GdUnitTestSuite
## Recovering memories through a keepsake, what the finale can cite, and saving the book.
## Rules come from game/data/aging/memory_rules.json.

var rules: HllMemoryRules
var state: CampaignState
var memory: HllMemory
var habits: HllMemory
var book: HllMemoryBook


func before_test() -> void:
	rules = HllMemoryRules.load_default()
	state = CampaignState.new()
	memory = HllMemory.new()
	habits = HllMemory.new(HllLoopRules.habit_config())
	book = HllMemoryBook.new(rules, memory, habits)


func _choice(storylet: String = "ep1_day_sock_trail", index: int = 0, day: int = 1) -> Dictionary:
	return HllMemoryEvents.from_journal_entry(
		{"day": day, "kind": "choice", "id": storylet, "data": {"index": index}}, 1
	)


func _days(count: int) -> void:
	for i in count:
		state.day_index += 1
		memory.end_day(state)
		habits.end_day(state)
		book.end_day(state)


# --- recovery ----------------------------------------------------------------------


func _forget(id: String = "lost") -> void:
	book.ingest(_choice(id), state)
	_days(200)
	assert_bool(memory.is_remembered(StringName("story_" + id))).is_false()


func test_a_keepsake_brings_a_forgotten_memory_back_once_per_event() -> void:
	_forget()
	var held: Array[StringName] = [&"photo"]
	var outcome := book.recover(&"story_lost", held, "rec_1", state)
	assert_int(outcome.status).is_equal(HllMemoryBook.Outcome.Status.RECOVERED)
	assert_float(memory.strength_of(&"story_lost")).is_equal(rules.recovery_to)
	assert_int(book.recover(&"story_lost", held, "rec_1", state).status).is_equal(
		HllMemoryBook.Outcome.Status.DUPLICATE
	)
	assert_int(book.records[&"story_lost"]["recoveries"]).is_equal(1)


func test_recovery_needs_the_keepsake_and_changes_nothing_without_it() -> void:
	_forget()
	var wrong: Array[StringName] = [&"toy"]
	var none: Array[StringName] = []
	for held in [wrong, none]:
		var outcome := book.recover(&"story_lost", held, "rec_x", state)
		assert_int(outcome.status).is_equal(HllMemoryBook.Outcome.Status.REFUSED)
	assert_float(memory.strength_of(&"story_lost")).is_equal(0.0)
	var held: Array[StringName] = [&"photo"]
	assert_bool(book.recover(&"story_lost", held, "rec_x", state).ok()).is_true()


func test_recovery_has_a_cooldown_and_a_limit() -> void:
	_forget()
	var held: Array[StringName] = [&"photo"]
	book.recover(&"story_lost", held, "rec_1", state)
	memory.entries[&"story_lost"]["strength"] = 0.1
	assert_int(book.recover(&"story_lost", held, "rec_2", state).status).is_equal(
		HllMemoryBook.Outcome.Status.REFUSED
	)
	for attempt in range(2, 2 + rules.max_recoveries + 1):
		state.day_index += rules.cooldown_days
		memory.entries[&"story_lost"]["strength"] = 0.1
		book.recover(&"story_lost", held, "rec_%d" % attempt, state)
	assert_int(book.records[&"story_lost"]["recoveries"]).is_equal(rules.max_recoveries)
	state.day_index += rules.cooldown_days
	memory.entries[&"story_lost"]["strength"] = 0.1
	assert_int(book.recover(&"story_lost", held, "rec_last", state).status).is_equal(
		HllMemoryBook.Outcome.Status.REFUSED
	)


func test_a_strong_memory_or_an_unknown_one_is_not_recovered() -> void:
	book.ingest(_choice(), state)
	var held: Array[StringName] = [&"photo"]
	assert_int(book.recover(&"story_ep1_day_sock_trail", held, "rec_1", state).status).is_equal(
		HllMemoryBook.Outcome.Status.REFUSED
	)
	assert_int(book.recover(&"story_nobody", held, "rec_2", state).status).is_equal(
		HllMemoryBook.Outcome.Status.INVALID
	)
	assert_int(book.recover(&"story_ep1_day_sock_trail", held, "Bad Id", state).status).is_equal(
		HllMemoryBook.Outcome.Status.INVALID
	)


# --- finale -------------------------------------------------------------------------


func test_the_finale_can_cite_what_is_remembered_and_refer_to_what_was_forgotten() -> void:
	book.ingest(_choice("kept"), state)
	book.ingest(_choice("lost"), state)
	for day in 150:
		state.day_index += 1
		book.ingest(_choice("kept", day, state.day_index), state)
		memory.end_day(state)
	var refs := book.finale_references()
	assert_int(refs.size()).is_equal(2)
	var kept: Dictionary = refs.filter(func(r: Dictionary) -> bool: return r["id"] == "story_kept")[0]
	var lost: Dictionary = refs.filter(func(r: Dictionary) -> bool: return r["id"] == "story_lost")[0]
	assert_bool(kept["cited"]).is_true()
	assert_bool(lost["cited"]).is_false()
	assert_bool(lost["remembered"]).is_false()
	assert_int(lost["day"]).is_equal(0)


# --- save ---------------------------------------------------------------------------


func test_the_book_round_trips_and_reattaches_kind_tuning() -> void:
	book.ingest(_choice(), state)
	book.ingest(HllMemoryEvents.from_friendship(&"biscuit", 1, 1), state)
	var saved := HllSaveCodec.revive(HllSaveCodec.plain_data(book.to_dict())) as Dictionary
	assert_str(HllSchema.validate(saved, HllMemoryBook.schema())).is_empty()
	var memory_back := HllMemory.from_dict(HllSaveCodec.plain_data(memory.to_dict()))
	var habits_back := HllMemory.new(HllLoopRules.habit_config())
	var back := HllMemoryBook.from_dict(saved, rules, memory_back, habits_back)
	assert_dict(back.to_dict()).is_equal(book.to_dict())
	assert_object(memory_back.config_of(&"friend_biscuit")).is_not_same(memory_back.config)
	assert_float(memory_back.config_of(&"friend_biscuit").fade_base).is_less(
		memory_back.config.fade_base
	)
	assert_int(back.ingest(_choice(), state).status).is_equal(
		HllMemoryBook.Outcome.Status.DUPLICATE
	)


func test_old_event_ids_are_dropped_after_a_week_and_the_table_stays_bounded() -> void:
	book.ingest(_choice(), state)
	_days(HllMemoryBook.PROCESSED_DAYS + 2)
	assert_dict(book.to_dict()["processed"]).is_empty()


func test_bad_rule_data_is_reported_and_not_used() -> void:
	var raw := {
		"version": 1,
		"kinds": {"skill": {"start": 0.5, "fade_scale": 1.0, "gain_scale": 1.0}},
		"captures": [{"event": "story_choice", "kind": "ghost", "table": "memory", "id": "x"}],
		"recovery": {"restore_to": 0.0, "cooldown_days": 1, "max_per_memory": 1},
		"finale": {"min_strength_to_cite": 0.2},
	}
	var bad := HllMemoryRules.from_dict(raw)
	assert_int(bad.problems.size()).is_equal(2)
	assert_bool(HllMemoryRules.from_dict({}).is_valid()).is_false()
