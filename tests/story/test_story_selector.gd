extends GdUnitTestSuite
## Selection rules: priority tiers, seeded determinism, once, choices, journal.


func _make(id: StringName, phase: Phase.Id, priority: int = 0, once: bool = false) -> HllStorylet:
	var s := HllStorylet.new()
	s.id = id
	s.phase = phase
	s.priority = priority
	s.once = once
	s.choices = [
		{"label": "go", "effects": [{"quality": &"clue_count", "op": "add", "value": 1}]},
		{"label": "chain", "effects": [], "follow_up": &"next_one"},
	]
	return s


func _selector_with(list: Array[HllStorylet]) -> HllStorySelector:
	var sel := HllStorySelector.new()
	for s in list:
		sel.add(s)
	return sel


func test_filters_by_phase_and_conditions() -> void:
	var day := _make(&"day_a", Phase.Id.DAY)
	var gated := _make(&"day_gated", Phase.Id.DAY)
	gated.conditions = [{"quality": &"vase_broken", "op": "flag"}]
	var night := _make(&"night_a", Phase.Id.NIGHT)
	var sel := _selector_with([day, gated, night])
	var state := CampaignState.new()
	assert_array(sel.eligible(state, Phase.Id.DAY)).contains_exactly([day])
	state.set_q(&"vase_broken", true)
	assert_int(sel.eligible(state, Phase.Id.DAY).size()).is_equal(2)


func test_priority_orders_and_limits_the_pick() -> void:
	var low := _make(&"a_low", Phase.Id.DAY, 0)
	var high := _make(&"b_high", Phase.Id.DAY, 5)
	var sel := _selector_with([low, high])
	var state := CampaignState.new()
	assert_array(sel.eligible(state, Phase.Id.DAY)).contains_exactly([high, low])
	for seed_value in 20:
		state.rng_seed = seed_value
		assert_object(sel.pick(state, Phase.Id.DAY)).is_same(high)


func test_pick_is_deterministic_for_same_state() -> void:
	var list: Array[HllStorylet] = []
	for i in 6:
		list.append(_make(StringName("d%d" % i), Phase.Id.DAY))
	var sel := _selector_with(list)
	var state := CampaignState.new()
	state.rng_seed = 777
	var first := sel.pick(state, Phase.Id.DAY)
	for i in 5:
		assert_object(sel.pick(state, Phase.Id.DAY)).is_same(first)


func test_seed_changes_spread_across_choices() -> void:
	var list: Array[HllStorylet] = []
	for i in 6:
		list.append(_make(StringName("d%d" % i), Phase.Id.DAY))
	var sel := _selector_with(list)
	var seen: Dictionary = {}
	var state := CampaignState.new()
	for seed_value in 60:
		state.rng_seed = seed_value
		seen[sel.pick(state, Phase.Id.DAY).id] = true
	assert_int(seen.size()).is_greater(2)


func test_weight_zero_is_never_picked_when_others_exist() -> void:
	var never := _make(&"never", Phase.Id.DAY)
	never.weight = 0.0
	var always := _make(&"always", Phase.Id.DAY)
	var sel := _selector_with([never, always])
	var state := CampaignState.new()
	for seed_value in 30:
		state.rng_seed = seed_value
		assert_object(sel.pick(state, Phase.Id.DAY)).is_same(always)


func test_once_fires_a_single_time() -> void:
	var once := _make(&"only_once", Phase.Id.DAY, 5, true)
	var other := _make(&"other", Phase.Id.DAY, 0)
	var sel := _selector_with([once, other])
	var state := CampaignState.new()
	assert_object(sel.begin(state, Phase.Id.DAY)).is_same(once)
	assert_bool(sel.has_fired(state, &"only_once")).is_true()
	assert_object(sel.begin(state, Phase.Id.DAY)).is_same(other)


func test_repeatable_storylet_stays_eligible() -> void:
	var rep := _make(&"repeat", Phase.Id.DAY, 5, false)
	var sel := _selector_with([rep])
	var state := CampaignState.new()
	sel.begin(state, Phase.Id.DAY)
	assert_object(sel.begin(state, Phase.Id.DAY)).is_same(rep)


func test_nothing_eligible_returns_null() -> void:
	var sel := _selector_with([_make(&"n", Phase.Id.NIGHT)])
	assert_object(sel.begin(CampaignState.new(), Phase.Id.DAY)).is_null()


func test_choice_applies_effects_logs_and_returns_follow_up() -> void:
	var s := _make(&"c", Phase.Id.DAY)
	var sel := _selector_with([s])
	var state := CampaignState.new()
	var follow := sel.apply_choice(state, s, 0)
	assert_str(String(follow)).is_empty()
	assert_float(float(state.get_q(&"clue_count"))).is_equal(1.0)
	var last: Dictionary = state.journal[state.journal.size() - 1]
	assert_str(String(last["kind"])).is_equal("choice")
	assert_str(String(last["id"])).is_equal("c")
	assert_int(int(last["data"]["index"])).is_equal(0)
	assert_str(String(sel.apply_choice(state, s, 1))).is_equal("next_one")


func test_choice_out_of_range_is_ignored() -> void:
	var s := _make(&"c", Phase.Id.DAY)
	var sel := _selector_with([s])
	var state := CampaignState.new()
	assert_str(String(sel.apply_choice(state, s, 9))).is_empty()
	assert_int(state.journal.size()).is_equal(0)


func test_journal_survives_save_round_trip_for_once() -> void:
	var once := _make(&"only_once", Phase.Id.DAY, 0, true)
	var sel := _selector_with([once])
	var state := CampaignState.new()
	sel.begin(state, Phase.Id.DAY)
	var loaded := CampaignState.from_dict(state.to_dict())
	assert_array(sel.eligible(loaded, Phase.Id.DAY)).is_empty()
