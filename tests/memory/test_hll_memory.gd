extends GdUnitTestSuite
## Memory aging rules (D016): reinforce, fade, forget, age scaling, progressive fade.

var cfg: HllAgingConfig


func before_test() -> void:
	cfg = HllAgingConfig.new()


func test_use_reinforces() -> void:
	var m: Dictionary = HllMemory.make_entry(&"friend", 0.4)
	var after: Dictionary = HllMemory.update(m, true, 0.0, cfg, 3)
	assert_float(after["strength"]).is_greater(0.4)
	assert_int(after["last_used_day"]).is_equal(3)


func test_gains_diminish_near_full() -> void:
	var low: float = HllMemory.gain_amount(0.2, cfg)
	var high: float = HllMemory.gain_amount(0.9, cfg)
	assert_float(high).is_less(low)
	var m: Dictionary = HllMemory.make_entry(&"x", 0.99)
	var after: Dictionary = HllMemory.update(m, true, 0.0, cfg)
	assert_float(after["strength"]).is_less_equal(1.0)


func test_unused_memory_fades() -> void:
	var m: Dictionary = HllMemory.make_entry(&"x", 0.5)
	var after: Dictionary = HllMemory.update(m, false, 0.0, cfg)
	assert_float(after["strength"]).is_less(0.5)


func test_update_does_not_mutate_input() -> void:
	var m: Dictionary = HllMemory.make_entry(&"x", 0.5)
	HllMemory.update(m, false, 0.0, cfg)
	assert_float(m["strength"]).is_equal(0.5)


func test_forgotten_at_zero_and_stays_forgotten() -> void:
	var m: Dictionary = HllMemory.make_entry(&"x", cfg.forget_below)
	var after: Dictionary = HllMemory.update(m, false, 0.0, cfg)
	assert_float(after["strength"]).is_equal(0.0)
	assert_bool(HllMemory.is_forgotten(after)).is_true()
	var revived: Dictionary = HllMemory.update(after, true, 0.0, cfg)
	assert_float(revived["strength"]).is_equal(0.0)


func test_older_characters_fade_faster() -> void:
	var young: float = HllMemory.fade_amount(0.5, 0.0, cfg)
	var old: float = HllMemory.fade_amount(0.5, 40.0, cfg)
	assert_float(old).is_greater(young)


func test_strong_memories_fade_slower() -> void:
	var weak: float = HllMemory.fade_amount(0.2, 5.0, cfg)
	var strong: float = HllMemory.fade_amount(0.9, 5.0, cfg)
	assert_float(strong).is_less(weak)


func test_fade_is_progressive_never_a_cliff() -> void:
	var m: Dictionary = HllMemory.make_entry(&"x", 0.8)
	var previous: float = 0.8
	var steps: int = 0
	while float(m["strength"]) > 0.0 and steps < 500:
		m = HllMemory.update(m, false, float(steps), cfg)
		var drop: float = previous - float(m["strength"])
		assert_float(drop).is_greater_equal(0.0)
		# Only the last step may jump to zero, and then only from near the threshold.
		assert_float(drop).is_less(0.2)
		previous = float(m["strength"])
		steps += 1
	assert_int(steps).is_greater(5)
	assert_float(m["strength"]).is_equal(0.0)


func test_use_writes_quality_and_blocks_fade_that_day() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"crawl", state, 0.5)
	assert_float(state.get_q(&"mem_crawl")).is_equal(0.5)
	assert_bool(memory.use(&"crawl", state)).is_true()
	var used_strength: float = memory.strength_of(&"crawl")
	assert_float(used_strength).is_greater(0.5)
	memory.end_day(state)
	assert_float(memory.strength_of(&"crawl")).is_equal(used_strength)
	memory.end_day(state)
	assert_float(memory.strength_of(&"crawl")).is_less(used_strength)
	assert_float(state.get_q(&"mem_crawl")).is_equal(memory.strength_of(&"crawl"))


func test_end_day_ages_the_character() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.end_day(state)
	memory.end_day(state)
	assert_float(state.get_q(&"age_days")).is_equal(2.0)


func test_forgotten_memory_cannot_be_used() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"gone", state, 0.0)
	assert_bool(memory.use(&"gone", state)).is_false()
	assert_bool(memory.is_remembered(&"gone")).is_false()
	assert_bool(memory.use(&"never_learned", state)).is_false()


func test_unused_memory_is_eventually_forgotten() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"skill", state)
	for i in range(200):
		memory.end_day(state)
	assert_bool(memory.is_remembered(&"skill")).is_false()
	assert_float(state.get_q(&"mem_skill")).is_equal(0.0)
	assert_array(memory.ids_forgotten()).contains([&"skill"])


func test_save_round_trip() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"a", state, 0.7)
	var restored: HllMemory = HllMemory.from_dict(memory.to_dict(), cfg)
	assert_float(restored.strength_of(&"a")).is_equal(0.7)
	assert_int(memory.to_dict()["version"]).is_equal(HllMemory.SAVE_VERSION)


func test_used_today_survives_a_save_so_a_reload_fades_the_same() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"a", state, 0.7)
	memory.learn(&"b", state, 0.7)
	memory.use(&"a", state)
	assert_array(memory.to_dict()["used_today"]).is_equal(["a"])
	var restored := HllMemory.from_dict(memory.to_dict(), cfg)
	memory.end_day(state)
	restored.end_day(CampaignState.new())
	assert_float(restored.strength_of(&"a")).is_equal(memory.strength_of(&"a"))
	assert_float(restored.strength_of(&"b")).is_equal(memory.strength_of(&"b"))
	assert_float(restored.strength_of(&"b")).is_less(restored.strength_of(&"a"))


func test_a_save_without_the_used_list_loads_with_none_used() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new(cfg)
	memory.learn(&"a", state, 0.7)
	var old := memory.to_dict()
	old.erase("used_today")
	var restored := HllMemory.from_dict(old, cfg)
	assert_array(restored.to_dict()["used_today"]).is_empty()
	assert_float(restored.strength_of(&"a")).is_equal(0.7)


func test_a_used_id_with_no_memory_is_dropped_on_load() -> void:
	var raw := {"entries": {}, "used_today": ["ghost"]}
	assert_array(HllMemory.from_dict(raw, cfg).to_dict()["used_today"]).is_empty()


func test_simulation_ranks_habits() -> void:
	var curves: Dictionary = HllMemory.simulate(cfg, 30, {&"daily": 1, &"never": 0})
	var daily: Array = curves[&"daily"]
	var never: Array = curves[&"never"]
	assert_int(daily.size()).is_equal(30)
	assert_float(daily[29]).is_greater(never[29])
	assert_float(never[29]).is_less(cfg.start_strength)
