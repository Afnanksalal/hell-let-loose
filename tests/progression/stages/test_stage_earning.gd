extends GdUnitTestSuite
## Growing up is earned by what a character does: a memory formed, a memory used again, a
## milestone, the first use of a stage verb. Earning never goes down, repeating one thing is
## slow and variety is fast, and the book that keeps the totals is saved.

var rules: HllMemoryRules
var state: CampaignState
var memory: HllMemory
var habits: HllMemory
var chronicle: HllMemoryBook
var book: HllStageBook


func before_test() -> void:
	rules = HllMemoryRules.load_default()
	state = CampaignState.new()
	memory = HllMemory.new()
	habits = HllMemory.new(HllLoopRules.habit_config())
	chronicle = HllMemoryBook.new(rules, memory, habits)
	book = HllStageBook.new()


func _choice(storylet: String, index: int = 0) -> void:
	var event := HllMemoryEvents.from_journal_entry(
		{"day": state.day_index, "kind": "choice", "id": storylet, "data": {"index": index}}, 1
	)
	assert_bool(chronicle.ingest(event, state).ok()).is_true()


func _move(move: StringName) -> void:
	var event := HllMemoryEvents.from_battle_move(move, &"ana", state.day_index, 1, 0)
	assert_bool(chronicle.ingest(event, state).ok()).is_true()


## A day passes: the tables fade, the book looks.
func _dawn(stage: int = 1) -> void:
	memory.end_day(state)
	habits.end_day(state)
	chronicle.end_day(state)
	HllStageEarning.observe(book, state, chronicle, stage)
	state.day_index += 1


func test_credit_halves_and_more_for_a_thing_done_again() -> void:
	var first := book.credit(&"mastery", "scales", 1.0)
	var second := book.credit(&"mastery", "scales", 1.0)
	var third := book.credit(&"mastery", "scales", 1.0)
	assert_float(first).is_equal(1.0)
	assert_float(second).is_equal_approx(HllStageBook.REPEAT_FACTOR, 0.0001)
	assert_float(third).is_equal_approx(pow(HllStageBook.REPEAT_FACTOR, 2.0), 0.0001)
	assert_float(book.earned.mastery).is_equal_approx(first + second + third, 0.0001)


func test_a_repeat_never_falls_below_the_floor_and_never_to_zero() -> void:
	var last := 1.0
	for i in 60:
		last = book.credit(&"story", "same", 1.0)
	assert_float(last).is_equal_approx(HllStageBook.REPEAT_FLOOR, 0.0001)
	assert_float(last).is_greater(0.0)


func test_grinding_one_thing_is_slower_than_trying_many() -> void:
	var grind := HllStageBook.new()
	var variety := HllStageBook.new()
	for i in 20:
		grind.credit(&"mastery", "one", 1.0)
		variety.credit(&"mastery", "thing_%d" % i, 1.0)
	assert_float(variety.earned.mastery).is_equal_approx(20.0, 0.0001)
	assert_float(grind.earned.mastery).is_less(3.0)
	assert_float(grind.earned.mastery).is_greater(2.0)


func test_a_signal_that_does_not_exist_earns_nothing() -> void:
	assert_float(book.credit(&"luck", "x", 1.0)).is_equal(0.0)
	assert_float(book.earned.memories).is_equal(0.0)


func test_a_book_with_no_room_counts_a_new_thing_at_the_floor() -> void:
	for i in HllStageBook.MAX_REPEATS:
		book.credit(&"memories", "k%d" % i, 1.0)
	assert_dict(book.repeats).has_size(HllStageBook.MAX_REPEATS)
	var extra := book.credit(&"memories", "one_too_many", 1.0)
	assert_float(extra).is_equal_approx(HllStageBook.REPEAT_FLOOR, 0.0001)
	assert_dict(book.repeats).has_size(HllStageBook.MAX_REPEATS)


func test_a_story_choice_earns_memory_and_story_once() -> void:
	_choice("day_cookie_heist")
	_dawn()
	assert_float(book.earned.memories).is_equal(1.0)
	assert_float(book.earned.story).is_equal(1.0)
	_dawn()
	assert_float(book.earned.memories).is_equal(1.0)
	assert_float(book.earned.story).is_equal(1.0)


func test_a_skill_that_is_learned_earns_mastery() -> void:
	_move(&"binky_blast")
	_dawn()
	assert_float(book.earned.mastery).is_equal(1.0)
	assert_float(book.earned.memories).is_equal(1.0)


func test_fading_never_takes_earning_back() -> void:
	_choice("day_cookie_heist")
	_move(&"binky_blast")
	_dawn()
	var before := book.earned.to_dict()
	for i in 120:
		_dawn()
	assert_dict(book.earned.to_dict()).is_equal(before)


func test_using_a_memory_again_on_a_later_day_earns_less_each_time() -> void:
	_move(&"binky_blast")
	_dawn()
	var base := book.earned.mastery
	var gains: Array[float] = []
	for i in 6:
		_move(&"binky_blast")
		_dawn()
		gains.append(book.earned.mastery - base)
		base = book.earned.mastery
	assert_float(gains[0]).is_equal_approx(HllStageEarning.REUSED, 0.0001)
	for i in range(1, gains.size()):
		assert_float(gains[i]).is_less(gains[i - 1])
		assert_float(gains[i]).is_greater(0.0)


func test_practice_is_counted_afresh_in_a_new_stage() -> void:
	_move(&"binky_blast")
	_dawn(1)
	for i in 5:
		_move(&"binky_blast")
		_dawn(1)
	var tired := book.earned.mastery
	_move(&"binky_blast")
	_dawn(1)
	var again_same_stage := book.earned.mastery - tired
	tired = book.earned.mastery
	_move(&"binky_blast")
	_dawn(2)
	var new_stage := book.earned.mastery - tired
	assert_float(new_stage).is_equal_approx(HllStageEarning.REUSED, 0.0001)
	assert_float(new_stage).is_greater(again_same_stage)


func test_a_milestone_earns_once() -> void:
	_dawn()
	state.set_q(&"milestone_first_win", true)
	_dawn()
	assert_float(book.earned.milestones).is_equal(1.0)
	_dawn()
	assert_float(book.earned.milestones).is_equal(1.0)
	state.set_q(&"milestone_dog_friend", true)
	_dawn()
	assert_float(book.earned.milestones).is_equal(2.0)


func test_the_first_use_of_a_stage_verb_is_a_milestone() -> void:
	var catalogue := HllStageSamples.catalogue()
	var legacy := HllStageSamples.legacy_at(&"ana", 0, 0)
	book.note_verb(catalogue, legacy, &"ana", &"crawl")
	assert_float(book.earned.milestones).is_equal(1.0)
	book.note_verb(catalogue, legacy, &"ana", &"crawl")
	assert_float(book.earned.milestones).is_equal(1.0)
	book.note_verb(catalogue, legacy, &"ana", &"babble")
	assert_float(book.earned.milestones).is_equal(2.0)
	book.note_verb(catalogue, legacy, &"ana", &"not_a_verb")
	assert_float(book.earned.milestones).is_equal(2.0)


func test_using_a_stage_verb_again_is_practice_worth_less_each_time() -> void:
	var catalogue := HllStageSamples.catalogue()
	var legacy := HllStageSamples.legacy_at(&"ana", 0, 0)
	var last := 0.0
	var step := 1.0
	for i in 5:
		book.note_verb(catalogue, legacy, &"ana", &"crawl")
		var gain := book.earned.mastery - last
		assert_float(gain).is_less(step + 0.0001)
		assert_float(gain).is_greater(0.0)
		step = gain
		last = book.earned.mastery
	assert_float(book.earned.mastery).is_less(1.5)


func test_an_old_save_only_looks_the_first_time() -> void:
	_choice("day_cookie_heist")
	_move(&"binky_blast")
	state.set_q(&"milestone_first_win", true)
	var old := HllStageBook.new().to_dict()
	for key in ["earned", "repeats", "observed"]:
		old.erase(key)
	old["baselines"] = {"ana": {"stage": 1, "signals": HllStageSignals.new().to_dict()}}
	assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(old))).is_empty()
	var loaded := HllStageBook.from_dict(old)
	assert_dict(loaded.baselines).is_empty()
	HllStageEarning.observe(loaded, state, chronicle, 1)
	assert_float(loaded.earned.memories).is_equal(0.0)
	assert_float(loaded.earned.milestones).is_equal(0.0)
	_choice("day_vase_wobble")
	HllStageEarning.observe(loaded, state, chronicle, 1)
	assert_float(loaded.earned.story).is_equal(1.0)


func test_earning_survives_a_save_and_the_next_dawn_agrees() -> void:
	_choice("day_cookie_heist")
	_move(&"binky_blast")
	_dawn()
	var saved: Dictionary = HllSaveCodec.plain_data(book.to_dict())
	assert_str(HllStageBook.problem_with(saved)).is_empty()
	var loaded := HllStageBook.from_dict(saved)
	assert_dict(loaded.to_dict()).is_equal(book.to_dict())
	_move(&"binky_blast")
	_choice("day_vase_wobble")
	memory.end_day(state)
	habits.end_day(state)
	HllStageEarning.observe(book, state, chronicle, 1)
	HllStageEarning.observe(loaded, state, chronicle, 1)
	assert_dict(loaded.to_dict()).is_equal(book.to_dict())


func test_a_save_with_hostile_earning_is_refused() -> void:
	var raw: Dictionary = HllSaveCodec.plain_data(HllStageBook.empty_dict())
	var bad: Dictionary = raw.duplicate(true)
	bad["earned"]["story"] = -1.0
	assert_str(HllStageBook.problem_with(bad)).is_not_empty()
	bad = raw.duplicate(true)
	bad["observed"]["ready"] = "yes"
	assert_str(HllStageBook.problem_with(bad)).is_not_empty()
	bad = raw.duplicate(true)
	bad["repeats"] = {"x": -4}
	assert_str(HllStageBook.problem_with(bad)).is_not_empty()
	bad = raw.duplicate(true)
	bad["observed"]["memories"] = {"a": "b"}
	assert_str(HllStageBook.problem_with(bad)).is_not_empty()


func test_earning_is_the_same_for_the_same_play() -> void:
	var first := _life(5)
	var second := _life(5)
	assert_dict(first).is_equal(second)
	assert_float(float(first["story"])).is_greater(0.0)


## Plays `days` days of the same few memories and returns what was earned.
func _life(days: int) -> Dictionary:
	var local_state := CampaignState.new()
	var local_memory := HllMemory.new()
	var local_habits := HllMemory.new(HllLoopRules.habit_config())
	var local_chronicle := HllMemoryBook.new(rules, local_memory, local_habits)
	var local_book := HllStageBook.new()
	for day in days:
		local_state.day_index = day
		var event := HllMemoryEvents.from_journal_entry(
			{"day": day, "kind": "choice", "id": "day_cookie_heist", "data": {"index": day % 3}}, 1
		)
		local_chronicle.ingest(event, local_state)
		local_memory.end_day(local_state)
		HllStageEarning.observe(local_book, local_state, local_chronicle, 0)
	return local_book.earned.to_dict()
