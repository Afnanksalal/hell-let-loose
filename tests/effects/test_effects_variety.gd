# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Variety (D133, D136): the same day does not give the same night twice, narration does not
## repeat until its pool is used up, and seeded property tests keep the whole system in range.
## A failure names the seed; replay it with HLL_FUZZ_SEED=<seed> (HLL_FUZZ_ITERATIONS for more).

const F = preload("res://tests/effects/effects_fixture.gd")
const ANA: StringName = EffectsFixture.ANA
const GIVING: Array[String] = [
	"effect_gained", "effect_intensified", "effect_refreshed", "effect_extended", "effect_ignored"
]


## The states a night gave, as a sorted list of "state@level" texts.
func _signature(result: HllEffectsResult) -> Array[String]:
	var out: Array[String] = []
	for event in result.events:
		if GIVING.has(String(event["type"])):
			out.append("%s@%d" % [event["state"], event["level"]])
	out.sort()
	return out


func _states_of(result: HllEffectsResult) -> Array[StringName]:
	var out: Array[StringName] = []
	for event in result.events:
		if GIVING.has(String(event["type"])):
			out.append(event["state"])
	out.sort()
	return out


## Plays `days` identical days (activity -> times) for one baby and returns each night.
func _repeat_day(
	effects: HllEffects, seed_value: int, activity: StringName, times: int, days: int
) -> Array[HllEffectsResult]:
	var out: Array[HllEffectsResult] = []
	for day in days:
		F.tally(effects, ANA, activity, times)
		out.append(effects.settle(seed_value, day + 1))
		effects.night_passed()
	return out


# --- the same day twice ---------------------------------------------------------------


func test_a_rule_never_gives_the_same_state_twice_in_a_row() -> void:
	var days: Array[Array] = [
		[&"drank_milk", 4],
		[&"ate_cookie", 3],
		[&"played_in_mud", 1],
		[&"hugged_dog", 1],
		[&"cried_loudly", 3],
		[&"hugged_blanket", 1],
		[&"ate_mashed_peas", 2],
		[&"took_bath", 1],
		[&"napped", 1],
	]
	for day: Array in days:
		var effects := F.shipped([ANA])
		var last: Dictionary = {}
		var checked := 0
		for night in _repeat_day(effects, 11, day[0], day[1], 60):
			for event in night.events:
				if not GIVING.has(String(event["type"])):
					continue
				var rule: StringName = event["rule"]
				if last.has(rule):
					checked += 1
					(
						assert_str(String(event["state"]))
						. override_failure_message("%s repeated %s" % [rule, last[rule]])
						. is_not_equal(String(last[rule]))
					)
				last[rule] = event["state"]
		assert_int(checked).override_failure_message(String(day[0])).is_greater(20)


func test_the_same_day_gives_several_different_nights() -> void:
	var effects := F.shipped([ANA])
	var nights := _repeat_day(effects, 21, &"drank_milk", 4, 80)
	var states: Dictionary = {}
	var signatures: Dictionary = {}
	for night in nights:
		for state_id in _states_of(night):
			states[state_id] = true
		signatures[",".join(_signature(night))] = true
	assert_int(states.size()).is_greater_equal(3)
	assert_int(signatures.size()).is_greater_equal(4)


func test_a_day_of_the_same_activity_still_misses_now_and_then() -> void:
	var effects := F.shipped([ANA])
	var nights := _repeat_day(effects, 5, &"drank_milk", 4, 100)
	var quiet := 0
	for night in nights:
		if _signature(night).is_empty():
			quiet += 1
	assert_int(quiet).is_between(1, 40)


func test_the_same_seed_gives_the_same_nights() -> void:
	var first := _repeat_day(F.shipped([ANA]), 99, &"ate_cookie", 3, 30)
	var second := _repeat_day(F.shipped([ANA]), 99, &"ate_cookie", 3, 30)
	for i in first.size():
		assert_array(first[i].events).is_equal(second[i].events)


func test_a_different_seed_gives_different_nights() -> void:
	var first := _repeat_day(F.shipped([ANA]), 1, &"ate_cookie", 3, 30)
	var second := _repeat_day(F.shipped([ANA]), 2, &"ate_cookie", 3, 30)
	var different := 0
	for i in first.size():
		if first[i].events != second[i].events:
			different += 1
	assert_int(different).is_greater(10)


func test_babies_with_the_same_day_get_their_own_dice() -> void:
	var effects := F.shipped([ANA, F.BO])
	var apart := 0
	for day in 40:
		F.tally(effects, ANA, &"drank_milk", 4)
		F.tally(effects, F.BO, &"drank_milk", 4)
		var result := effects.settle(31, day + 1)
		var by_baby: Dictionary = {}
		for event in result.events:
			if GIVING.has(String(event["type"])):
				by_baby[event["actor"]] = event["state"]
		if by_baby.size() == 2 and by_baby[ANA] != by_baby[F.BO]:
			apart += 1
		effects.night_passed()
	assert_int(apart).is_greater(5)


func test_a_hundred_days_of_different_play_give_no_two_equal_nights() -> void:
	var effects := F.shipped([ANA])
	var rng := HllTestRng.new(HllFuzz.env_seed(7))
	var activities := HllEffectsCatalogue.shared().activity_ids()
	var previous := ""
	var fired := 0
	for day in 100:
		for _i in rng.int_in(1, 4):
			F.tally(effects, ANA, rng.pick(activities), rng.int_in(1, 4))
		var night := effects.settle(rng.int_in(1, 1000000), day + 1)
		var signature := ",".join(_signature(night))
		if not signature.is_empty():
			fired += 1
			assert_str(signature).override_failure_message("day %d" % day).is_not_equal(previous)
			previous = signature
		effects.night_passed()
	assert_int(fired).is_greater(60)


func test_the_openers_of_a_hundred_nights_repeat_only_after_the_pool_is_used_up() -> void:
	var effects := F.shipped([ANA])
	var openers := effects.catalogue.grammar.openers
	var told: Array[int] = []
	for night in _repeat_day(effects, 12, &"drank_milk", 4, 120):
		for event in night.events:
			if not GIVING.has(String(event["type"])) or event["type"] == &"effect_ignored":
				continue
			for i in openers.size():
				if String(event["line"]).begins_with(openers[i]):
					told.append(i)
	assert_int(told.size()).is_greater(50)
	for start in range(0, told.size() - openers.size() + 1, openers.size()):
		var round_picks := told.slice(start, start + openers.size())
		round_picks.sort()
		var unique: Array[int] = []
		for i in round_picks:
			if not unique.has(i):
				unique.append(i)
		assert_int(unique.size()).is_equal(openers.size())


# --- narration ---------------------------------------------------------------------------


func test_a_pool_is_used_up_before_any_entry_repeats() -> void:
	var rng := HllBattleRng.from_seed(3)
	for size in [1, 2, 3, 7, 12, 16]:
		var seen: Dictionary[String, Array] = {}
		var previous := -1
		for round_index in 5:
			var picked: Array[int] = []
			for _i in size:
				var index := HllEffectsNarrator.pick("p", size, seen, rng)
				if size > 1:
					assert_int(index).override_failure_message("size %d" % size).is_not_equal(
						previous
					)
				previous = index
				picked.append(index)
			picked.sort()
			var expected: Array[int] = []
			for i in size:
				expected.append(i)
			(
				assert_array(picked)
				. override_failure_message("size %d round %d" % [size, round_index])
				. is_equal(expected)
			)


func test_an_empty_pool_gives_nothing() -> void:
	var seen: Dictionary[String, Array] = {}
	assert_int(HllEffectsNarrator.pick("p", 0, seen, HllBattleRng.from_seed(1))).is_equal(-1)
	assert_dict(seen).is_empty()


func test_the_gain_lines_of_a_state_do_not_repeat_until_all_were_told() -> void:
	var catalogue := HllEffectsCatalogue.shared()
	var state := catalogue.state(&"diarrhea")
	var seen: Dictionary[String, Array] = {}
	var rng := HllBattleRng.from_seed(8)
	var lines: Array[String] = []
	for _i in state.gain_lines.size():
		var text := HllEffectsNarrator.gain_line(catalogue, state, "Ana", seen, rng)
		lines.append(text)
	var own: Array[String] = []
	for text in lines:
		for candidate in state.gain_lines:
			if text.contains(candidate.replace("{baby}", "Ana")):
				own.append(candidate)
	var unique: Array[String] = []
	for candidate in own:
		if not unique.has(candidate):
			unique.append(candidate)
	assert_int(unique.size()).is_equal(state.gain_lines.size())


func test_what_was_told_is_kept_in_the_save() -> void:
	var effects := F.shipped([ANA])
	_repeat_day(effects, 4, &"drank_milk", 4, 6)
	assert_bool(effects.data.seen.is_empty()).is_false()
	var copy := HllEffects.from_dict(effects.to_dict())
	assert_object(copy).is_not_null()
	assert_dict(copy.data.seen).is_equal(effects.data.seen)


func test_every_baby_has_a_gain_line_for_each_night_it_gets_a_state() -> void:
	var effects := F.shipped([ANA])
	var nights := _repeat_day(effects, 14, &"ate_mashed_peas", 3, 40)
	for night in nights:
		for event in night.events:
			if String(event["type"]) == "effect_gained":
				assert_str(String(event["line"])).is_not_empty()
				assert_str(String(event["line"])).contains("Ana")


# --- seeded property tests ----------------------------------------------------------------


func _check_invariants(effects: HllEffects, label: String) -> void:
	var catalogue := effects.catalogue
	(
		assert_str(HllSchema.validate(effects.to_dict(), HllEffectsData.schema()))
		. override_failure_message(label)
		. is_empty()
	)
	for actor in effects.actors():
		var held: HllEffectsData.Held = effects.data.actors[actor]
		assert_int(held.order.size()).override_failure_message(label).is_less_equal(
			HllEffectsData.MAX_ACTIVE
		)
		assert_int(held.entries.size()).is_equal(held.order.size())
		for id in held.order:
			var def := catalogue.state(id)
			var entry: HllEffectsData.Entry = held.entries[id]
			assert_int(entry.level).override_failure_message(label).is_between(1, def.max_level)
			assert_int(entry.nights).override_failure_message(label).is_between(1, def.max_nights)
			assert_bool(def.is_combo()).is_false()
		for activity_id in held.tally:
			assert_float(held.tally[activity_id]).is_less_equal(
				catalogue.activity(activity_id).daily_cap
			)
		var skills := effects.skills(actor)
		assert_int(skills.size()).is_less_equal(HllEffectsView.MAX_SKILLS)
		for move_id in skills:
			(
				assert_bool(HllEffectsBattle.shared().moves().has(move_id))
				. override_failure_message("%s: %s" % [label, move_id])
				. is_true()
			)
		var bonus := HllPowerBook.Bonus.new()
		effects.apply_battle(actor, bonus)
		assert_int(bonus.hp_delta).is_between(-HllEffectsView.HP_LIMIT, HllEffectsView.HP_LIMIT)
		var mods := effects.modifiers(actor)
		assert_float(mods["noise"]).is_between(
			HllEffectsView.NOISE_RANGE.x, HllEffectsView.NOISE_RANGE.y
		)
		assert_float(mods["suspicion"]).is_between(
			HllEffectsView.SUSPICION_RANGE.x, HllEffectsView.SUSPICION_RANGE.y
		)
		assert_float(mods["cry"]).is_between(HllEffectsView.CRY_RANGE.x, HllEffectsView.CRY_RANGE.y)


func test_random_play_keeps_every_invariant_and_the_save_round_trips() -> void:
	var base_seed := HllFuzz.env_seed(2024)
	var rounds := mini(HllFuzz.env_iterations(6), 40)
	var catalogue := HllEffectsCatalogue.shared()
	var activities := catalogue.activity_ids()
	var events := ["caught_sunset", "detected_return", "nothing"]
	for round_index in rounds:
		var seed_value := base_seed + round_index
		var rng := HllTestRng.new(seed_value)
		var babies: Array[StringName] = [&"a", &"b", &"c"]
		var effects := F.shipped(babies)
		for day in 60:
			for _i in rng.int_in(0, 12):
				var baby: StringName = rng.pick(babies)
				effects.record(baby, rng.pick(activities), rng.int_in(1, 6))
			if rng.chance(0.3):
				effects.reset_on(StringName(rng.pick(events)))
			effects.settle(rng.int_in(0, 9999999), day + 1)
			if rng.chance(0.8):
				effects.night_passed()
			_check_invariants(effects, "seed %d day %d" % [seed_value, day])
			var saved := effects.to_dict()
			var copy := HllEffects.from_dict(JSON.parse_string(JSON.stringify(saved)))
			(
				assert_object(copy)
				. override_failure_message("seed %d day %d" % [seed_value, day])
				. is_not_null()
			)
			(
				assert_dict(copy.to_dict())
				. override_failure_message("seed %d day %d" % [seed_value, day])
				. is_equal(saved)
			)
			if rng.chance(0.2):
				effects = copy


func test_a_resumed_game_plays_on_exactly_like_one_that_never_stopped() -> void:
	var first := F.shipped([ANA])
	var second := F.shipped([ANA])
	var catalogue := HllEffectsCatalogue.shared()
	var activities := catalogue.activity_ids()
	var rng := HllTestRng.new(HllFuzz.env_seed(33))
	for day in 40:
		var activity: StringName = rng.pick(activities)
		var times := rng.int_in(1, 5)
		var night := rng.int_in(1, 99999)
		F.tally(first, ANA, activity, times)
		F.tally(second, ANA, activity, times)
		var a := first.settle(night, day + 1)
		var b := second.settle(night, day + 1)
		assert_array(a.events).is_equal(b.events)
		first.night_passed()
		second.night_passed()
		if day % 5 == 0:
			second = HllEffects.from_dict(JSON.parse_string(JSON.stringify(second.to_dict())))
		assert_dict(first.to_dict()).is_equal(second.to_dict())
