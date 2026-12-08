extends GdUnitTestSuite
## Memories captured from real events: capture, reinforcement, fading by kind, forgetting and
## recovery through a keepsake. Rules come from game/data/aging/memory_rules.json.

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


func test_the_shipped_rules_are_valid() -> void:
	assert_array(rules.problems).is_empty()
	assert_array(rules.kind_ids()).contains_exactly(
		[&"foe", &"friend", &"habit", &"skill", &"story"]
	)


func test_a_story_choice_becomes_a_memory_with_a_record() -> void:
	var outcome := book.ingest(_choice(), state)
	assert_int(outcome.status).is_equal(HllMemoryBook.Outcome.Status.CAPTURED)
	assert_str(String(outcome.id)).is_equal("story_ep1_day_sock_trail")
	assert_float(memory.strength_of(outcome.id)).is_equal(rules.start_of(&"story"))
	var record: Dictionary = book.records[outcome.id]
	assert_str(record["source"]).is_equal("story_choice")
	assert_str(record["anchor"]).is_equal("photo")
	assert_float(state.get_q(&"mem_story_ep1_day_sock_trail")).is_equal(0.55)


func test_a_household_habit_goes_to_the_habit_table_and_reinforces_it() -> void:
	habits.learn(&"dog", state, 0.3)
	var event := HllMemoryEvents.from_household_verb(&"feed_dog", &"ana", 1, 1, 1)
	var outcome := book.ingest(event, state)
	assert_int(outcome.status).is_equal(HllMemoryBook.Outcome.Status.REINFORCED)
	assert_float(habits.strength_of(&"dog")).is_greater(0.3)
	assert_bool(memory.has_memory(&"dog")).is_false()


func test_a_new_habit_event_creates_the_habit_with_its_own_kind() -> void:
	var event := HllMemoryEvents.from_household_verb(&"hide", &"bo", 2, 1, 1)
	assert_int(book.ingest(event, state).status).is_equal(HllMemoryBook.Outcome.Status.CAPTURED)
	assert_float(habits.strength_of(&"sneak")).is_equal(0.6)


func test_a_battle_move_and_a_won_fight_make_a_skill_and_a_foe_memory() -> void:
	var move := HllMemoryEvents.from_battle_move(&"tantrum_wail", &"ana", 3, 1, 2)
	assert_int(book.ingest(move, state).status).is_equal(HllMemoryBook.Outcome.Status.CAPTURED)
	var won := HllMemoryEvents.from_battle_result({"outcome": &"won"}, &"sock_monster", 3, 1)
	var outcome := book.ingest(won, state)
	assert_str(String(outcome.id)).is_equal("foe_sock_monster")
	var lost := HllMemoryEvents.from_battle_result({"outcome": &"lost"}, &"mobile", 4, 1)
	assert_int(book.ingest(lost, state).status).is_equal(HllMemoryBook.Outcome.Status.IGNORED)
	assert_bool(memory.has_memory(&"foe_mobile")).is_false()


func test_a_friendship_makes_a_friend_memory_with_a_photo_keepsake() -> void:
	var outcome := book.ingest(HllMemoryEvents.from_friendship(&"biscuit", 2, 1), state)
	assert_str(String(outcome.id)).is_equal("friend_biscuit")
	assert_str(book.records[outcome.id]["anchor"]).is_equal("photo")


func test_the_same_event_is_counted_once() -> void:
	book.ingest(_choice(), state)
	var strength := memory.strength_of(&"story_ep1_day_sock_trail")
	for i in 3:
		assert_int(book.ingest(_choice(), state).status).is_equal(
			HllMemoryBook.Outcome.Status.DUPLICATE
		)
	assert_float(memory.strength_of(&"story_ep1_day_sock_trail")).is_equal(strength)


func test_a_different_event_for_a_known_memory_reinforces_it() -> void:
	book.ingest(_choice("ep1_day_sock_trail", 0, 1), state)
	var before := memory.strength_of(&"story_ep1_day_sock_trail")
	var again := book.ingest(_choice("ep1_day_sock_trail", 1, 2), state)
	assert_int(again.status).is_equal(HllMemoryBook.Outcome.Status.REINFORCED)
	assert_float(memory.strength_of(&"story_ep1_day_sock_trail")).is_greater(before)
	assert_int(book.records.size()).is_equal(1)


func test_invalid_events_change_nothing() -> void:
	var before := book.to_dict()
	var bad: Array[Variant] = [
		{},
		{"type": "story_choice"},
		{"type": "story_choice", "event_id": "Bad Id", "storylet": "x"},
		{"type": "nonsense", "event_id": "e1"},
		{"type": "story_choice", "event_id": "e1"},
		{"type": "story_choice", "event_id": "e1", "storylet": "Has Space"},
		{"type": "story_choice", "event_id": "e1", "storylet": "x".repeat(65)},
		{"type": "story_choice", "event_id": "e1", "storylet": ["x"]},
		{"type": 3, "event_id": "e1"},
	]
	for event in bad:
		var outcome := book.ingest(event as Dictionary, state)
		assert_bool(outcome.ok()).is_false()
	assert_dict(book.to_dict()).is_equal(before)
	assert_bool(book.ingest(_choice(), state).ok()).is_true()


func test_an_event_with_no_rule_is_ignored() -> void:
	var event := HllMemoryEvents.from_household_verb(&"nap", &"ana", 1, 1, 1)
	assert_int(book.ingest(event, state).status).is_equal(HllMemoryBook.Outcome.Status.IGNORED)
	assert_dict(book.records).is_empty()


func test_journal_entries_that_are_not_choices_make_no_event() -> void:
	(
		assert_dict(
			HllMemoryEvents.from_journal_entry({"kind": "storylet", "id": "x", "day": 1}, 1)
		)
		. is_empty()
	)


func test_kinds_fade_at_their_own_pace() -> void:
	book.ingest(_choice(), state)
	book.ingest(HllMemoryEvents.from_battle_result({"outcome": &"won"}, &"mobile", 1, 1), state)
	_days(5)
	var story_loss := rules.start_of(&"story") - memory.strength_of(&"story_ep1_day_sock_trail")
	var foe_loss := rules.start_of(&"foe") - memory.strength_of(&"foe_mobile")
	assert_float(story_loss).is_greater(0.0)
	assert_float(story_loss).is_less(foe_loss)
	assert_float(rules.config_for(&"story", HllAgingConfig.new()).fade_base).is_less(
		rules.config_for(&"foe", HllAgingConfig.new()).fade_base
	)


func test_use_keeps_a_memory_and_neglect_forgets_it_but_the_record_stays() -> void:
	book.ingest(_choice("kept"), state)
	book.ingest(_choice("lost"), state)
	for day in 120:
		state.day_index += 1
		book.ingest(_choice("kept", day, state.day_index), state)
		memory.end_day(state)
		book.end_day(state)
	assert_bool(memory.is_remembered(&"story_kept")).is_true()
	assert_bool(memory.is_remembered(&"story_lost")).is_false()
	assert_bool(book.records.has(&"story_lost")).is_true()
	assert_float(state.get_q(&"mem_story_lost")).is_equal(0.0)


func test_a_forgotten_memory_is_not_revived_by_the_event_but_is_reported() -> void:
	book.ingest(_choice("lost"), state)
	_days(200)
	var outcome := book.ingest(_choice("lost", 1, 300), state)
	assert_int(outcome.status).is_equal(HllMemoryBook.Outcome.Status.FORGOTTEN)
	assert_float(memory.strength_of(&"story_lost")).is_equal(0.0)
