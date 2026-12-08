extends GdUnitTestSuite
## Checks the authored storylets in game/data/story and that day play changes
## the night and the morning.

const DIR := "res://game/data/story"

var _sel: HllStorySelector


func before_test() -> void:
	_sel = HllStorySelector.load_dir(DIR)


func _count(phase: Phase.Id) -> int:
	var n := 0
	for s in _sel.storylets:
		if s.phase == phase:
			n += 1
	return n


func _night_state(day_flags: Dictionary) -> CampaignState:
	var state := CampaignState.new()
	state.rng_seed = 42
	for key: StringName in day_flags:
		state.set_q(key, day_flags[key])
	return state


func _open_night(state: CampaignState) -> HllStorylet:
	var s := _sel.begin(state, Phase.Id.NIGHT)
	_sel.apply_choice(state, s, 0)
	return s


func test_content_size_and_coverage() -> void:
	assert_int(_sel.storylets.size()).is_greater_equal(14)
	for phase: Phase.Id in Phase.ORDER:
		assert_int(_count(phase)).is_greater_equal(3)


func test_ids_are_unique_and_match_filenames() -> void:
	var seen: Dictionary = {}
	for s in _sel.storylets:
		assert_bool(seen.has(s.id)).is_false()
		seen[s.id] = true
		assert_str(s.resource_path.get_file().get_basename()).is_equal(String(s.id))
		assert_str(s.text).is_not_empty()
		assert_array(s.choices).is_not_empty()


func test_every_choice_effect_and_condition_is_valid() -> void:
	var ops := ["set", "add"]
	var cops := [">=", "<=", "==", "flag", "not_flag"]
	for s in _sel.storylets:
		for cond in s.conditions:
			assert_bool(cops.has(cond["op"])).is_true()
		for choice in s.choices:
			assert_str(String(choice["label"])).is_not_empty()
			for effect: Dictionary in choice["effects"]:
				assert_bool(ops.has(effect["op"])).is_true()
			var follow := StringName(choice.get("follow_up", ""))
			if follow != &"":
				assert_object(_sel.find(follow)).is_not_null()


func test_at_least_three_night_openings_set_the_enemy() -> void:
	var openers := 0
	for s in _sel.storylets:
		if s.phase != Phase.Id.NIGHT:
			continue
		for choice in s.choices:
			var found := false
			for effect: Dictionary in choice["effects"]:
				if effect["quality"] == &"night_enemy":
					assert_bool([&"sock_monster", &"haunted_mobile"].has(effect["value"])).is_true()
					found = true
			if found:
				openers += 1
				break
	assert_int(openers).is_greater_equal(3)


func test_vase_and_cookie_days_open_different_nights() -> void:
	var vase_day := _night_state({&"vase_broken": true, &"suspicion": 55})
	var cookie_day := _night_state({&"cookies_eaten": 2, &"suspicion": 10})
	var a := _open_night(vase_day)
	var b := _open_night(cookie_day)
	assert_str(String(a.id)).is_equal("night_open_haunted_mobile")
	assert_str(String(b.id)).is_equal("night_open_sock_monster")
	assert_str(String(vase_day.get_q(&"night_enemy"))).is_equal("haunted_mobile")
	assert_str(String(cookie_day.get_q(&"night_enemy"))).is_equal("sock_monster")


func test_flashlight_day_opens_a_mobile_night() -> void:
	var state := _night_state({&"has_flashlight": true, &"suspicion": 10})
	assert_str(String(_open_night(state).id)).is_equal("night_open_mobile_lit")


func test_quiet_day_falls_back_to_sock_monster() -> void:
	var state := _night_state({})
	assert_str(String(_open_night(state).id)).is_equal("night_open_sock_fallback")


func test_dog_friend_adds_a_night_follow_up_and_a_clue() -> void:
	var state := _night_state({&"dog_friend": true, &"suspicion": 10})
	_open_night(state)
	var dog := _sel.begin(state, Phase.Id.NIGHT)
	assert_str(String(dog.id)).is_equal("night_dog_bark")
	_sel.apply_choice(state, dog, 0)
	assert_float(float(state.get_q(&"clue_count"))).is_equal(1.0)


func test_mornings_depend_on_result_and_suspicion() -> void:
	var cases := [
		[{&"night_won": true, &"suspicion": 10}, "morning_won_quiet"],
		[{&"night_won": true, &"suspicion": 80}, "morning_won_busted"],
		[{&"night_lost": true, &"suspicion": 10}, "morning_lost_hidden"],
		[{&"night_lost": true, &"suspicion": 80}, "morning_lost_busted"],
	]
	for c: Array in cases:
		var state := _night_state(c[0])
		var s := _sel.begin(state, Phase.Id.MORNING)
		assert_str(String(s.id)).is_equal(c[1])


func test_morning_choice_resets_night_flags() -> void:
	var state := _night_state({&"night_won": true, &"night_opened": true, &"suspicion": 10})
	var s := _sel.begin(state, Phase.Id.MORNING)
	_sel.apply_choice(state, s, 0)
	assert_bool(state.has_flag(&"night_won")).is_false()
	assert_bool(state.has_flag(&"night_opened")).is_false()


func test_content_run_is_replayable_from_seed() -> void:
	var ids: Array = []
	for round in 2:
		var state := _night_state({&"cookies_eaten": 1, &"vase_broken": true, &"suspicion": 20})
		var run: Array[String] = []
		for phase: Phase.Id in Phase.ORDER:
			var s := _sel.begin(state, phase)
			run.append(String(s.id))
			_sel.apply_choice(state, s, 0)
		ids.append(run)
	assert_array(ids[0]).is_equal(ids[1])
