# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The effects engine (D130 to D135): counting, settling, stacking, duration, counterplay,
## combos, skills and modifiers. Small content sets keep every number under the test's control.

const F = preload("res://tests/effects/effects_fixture.gd")
const ANA: StringName = EffectsFixture.ANA
const BO: StringName = EffectsFixture.BO


## Effects over the small content set (rule r1: `a` >= 2 gives s1 or s2).
func _small(state_props: Dictionary = {}, rule_props: Dictionary = {}) -> HllEffects:
	return F.over(F.small_registry(state_props, rule_props))


## Content with one rule that always fires and always gives `s1` once `s2` was its last pick.
func _one_state(state_props: Dictionary = {}) -> HllEffects:
	var registry := F.registry_of(
		[F.activity(&"a"), F.activity(&"cure_me")] as Array[HllEffectActivity],
		[F.state(&"s1", state_props), F.state(&"s2", state_props)] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 1], [&"s2", 1]], {"min_amount": 1.0})] as Array[HllEffectRule]
	)
	return F.over(registry)


# --- counting ---------------------------------------------------------------------------


func test_recording_accepts_known_babies_and_activities() -> void:
	var effects := _small()
	var result := effects.record(ANA, &"a", 2)
	assert_bool(result.ok()).is_true()
	assert_float(effects.data.actors[ANA].tally[&"a"]).is_equal(2.0)


func test_recording_for_an_unknown_baby_or_activity_changes_nothing() -> void:
	var effects := _small()
	assert_str(effects.record(BO, &"a", 1).problem).is_equal("unknown baby")
	assert_str(effects.record(ANA, &"nothing", 1).problem).is_equal("unknown activity")
	assert_dict(effects.data.actors[ANA].tally).is_empty()


func test_recording_refuses_times_outside_one_to_twenty() -> void:
	var effects := _small()
	for times in [0, -1, HllEffects.MAX_TIMES + 1, 1000000]:
		assert_bool(effects.record(ANA, &"a", times).ok()).is_false()
	assert_dict(effects.data.actors[ANA].tally).is_empty()


func test_the_tally_stops_at_the_activitys_daily_cap() -> void:
	var registry := F.registry_of(
		[F.activity(&"a", {"daily_cap": 3.0})] as Array[HllEffectActivity],
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 1], [&"s2", 1]])] as Array[HllEffectRule]
	)
	var effects := F.over(registry)
	F.tally(effects, ANA, &"a", 10)
	assert_float(effects.data.actors[ANA].tally[&"a"]).is_equal(3.0)


func test_an_activity_with_a_bigger_amount_counts_that_amount() -> void:
	var registry := F.registry_of(
		[F.activity(&"a", {"amount": 2.5})] as Array[HllEffectActivity],
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 1], [&"s2", 1]])] as Array[HllEffectRule]
	)
	var effects := F.over(registry)
	effects.record(ANA, &"a", 2)
	assert_float(effects.data.actors[ANA].tally[&"a"]).is_equal(5.0)


func test_a_verb_with_no_activity_is_not_a_problem() -> void:
	var effects := F.shipped()
	var result := effects.record_verb(ANA, &"climb", &"")
	assert_bool(result.ok()).is_true()
	assert_array(result.events).is_empty()
	assert_dict(effects.data.actors[ANA].tally).is_empty()


func test_a_household_verb_counts_the_activities_it_means() -> void:
	var effects := F.shipped()
	effects.record_verb(ANA, &"feed", &"")
	effects.record_verb(ANA, &"take", &"toy")
	effects.record_verb(ANA, &"take", &"cookie")
	var tally: Dictionary = effects.data.actors[ANA].tally
	assert_float(tally[&"drank_milk"]).is_equal(1.0)
	assert_float(tally[&"played_with_toy"]).is_equal(1.0)
	assert_float(tally[&"raided_cookie_jar"]).is_equal(1.0)
	assert_bool(effects.record_verb(BO, &"feed", &"").ok()).is_true()
	assert_bool(effects.record_verb(&"ghost", &"feed", &"").ok()).is_false()


func test_a_baby_cannot_track_more_than_the_cap_of_different_activities() -> void:
	var activities: Array[HllEffectActivity] = []
	for i in HllEffectsData.MAX_TALLY + 1:
		activities.append(F.activity(StringName("act_%d" % i)))
	var registry := F.registry_of(
		activities,
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"act_0", [[&"s1", 1], [&"s2", 1]])] as Array[HllEffectRule]
	)
	var effects := F.over(registry)
	for i in HllEffectsData.MAX_TALLY:
		assert_bool(effects.record(ANA, StringName("act_%d" % i), 1).ok()).is_true()
	(
		assert_bool(effects.record(ANA, StringName("act_%d" % HllEffectsData.MAX_TALLY), 1).ok())
		. is_false()
	)
	assert_bool(effects.record(ANA, &"act_0", 1).ok()).is_true()


# --- babies -----------------------------------------------------------------------------


func test_babies_are_limited_and_named_in_lower_snake_case() -> void:
	var effects := HllEffects.new(HllEffectsCatalogue.shared())
	assert_str(effects.add_actor(&"Bad Name")).is_not_empty()
	assert_str(effects.add_actor(&"")).is_not_empty()
	for i in HllEffectsData.MAX_ACTORS:
		assert_str(effects.add_actor(StringName("baby_%d" % i))).is_empty()
	assert_str(effects.add_actor(&"one_too_many")).is_not_empty()
	assert_str(effects.add_actor(&"baby_0")).is_empty()
	effects.remove_actor(&"baby_0")
	assert_bool(effects.has_actor(&"baby_0")).is_false()
	assert_int(effects.actors().size()).is_equal(HllEffectsData.MAX_ACTORS - 1)


# --- settling: thresholds, chance, prevention -------------------------------------------


func test_below_the_threshold_nothing_happens() -> void:
	var effects := _small()
	F.tally(effects, ANA, &"a", 1)
	var result := effects.settle(1, 1)
	assert_array(result.events).is_empty()
	assert_array(F.held_ids(effects, ANA)).is_empty()


func test_at_the_threshold_the_rule_fires_and_the_day_is_cleared() -> void:
	var effects := _small()
	F.tally(effects, ANA, &"a", 2)
	var result := effects.settle(1, 1)
	assert_int(result.of_type(&"effect_gained").size()).is_equal(1)
	assert_int(F.held_ids(effects, ANA).size()).is_equal(1)
	assert_dict(effects.data.actors[ANA].tally).is_empty()
	assert_array(effects.settle(1, 2).events).is_empty()


func test_a_rule_with_an_upper_limit_does_not_fire_above_it() -> void:
	var effects := _small({}, {"min_amount": 1.0, "max_amount": 2.0})
	F.tally(effects, ANA, &"a", 3)
	assert_array(effects.settle(1, 1).events).is_empty()
	F.tally(effects, ANA, &"a", 2)
	assert_int(effects.settle(1, 2).of_type(&"effect_gained").size()).is_equal(1)


func test_a_none_rule_fires_only_when_nothing_was_done() -> void:
	var effects := _small({}, {"min_amount": 0.0, "max_amount": 0.0})
	assert_int(effects.settle(1, 1).of_type(&"effect_gained").size()).is_equal(1)
	var other := _small({}, {"min_amount": 0.0, "max_amount": 0.0})
	F.tally(other, ANA, &"a", 1)
	assert_array(other.settle(1, 1).events).is_empty()


func test_a_failed_chance_roll_is_reported_and_gives_nothing() -> void:
	var effects := _small({}, {"chance": 0.05})
	var missed := 0
	for day in 40:
		F.tally(effects, ANA, &"a", 2)
		var result := effects.settle(3, day)
		missed += result.of_type(&"effect_missed").size()
	assert_int(missed).is_greater(30)


func test_counterplay_before_the_night_prevents_the_rule() -> void:
	var effects := _small({}, {"prevented_by": [&"cure_me"]})
	F.tally(effects, ANA, &"a", 2)
	F.tally(effects, ANA, &"cure_me", 1)
	var result := effects.settle(1, 1)
	assert_int(result.of_type(&"effect_prevented").size()).is_equal(1)
	assert_str(String(result.of_type(&"effect_prevented")[0]["by"])).is_equal("cure_me")
	assert_array(F.held_ids(effects, ANA)).is_empty()


func test_levels_grow_with_the_tally_and_are_capped() -> void:
	var low := _one_state()
	F.tally(low, ANA, &"a", 1)
	low.settle(1, 1)
	assert_int(low.active(ANA)[0]["level"]).is_equal(1)
	var high := _one_state()
	F.tally(high, ANA, &"a", 3)
	high.settle(1, 1)
	assert_int(high.active(ANA)[0]["level"]).is_equal(3)
	var capped := _one_state({"max_level": 2})
	F.tally(capped, ANA, &"a", 8)
	capped.settle(1, 1)
	assert_int(capped.active(ANA)[0]["level"]).is_equal(2)


func test_each_baby_is_settled_on_its_own_tally() -> void:
	var effects := F.over(F.small_registry(), [ANA, BO])
	F.tally(effects, ANA, &"a", 3)
	var result := effects.settle(9, 1)
	assert_int(result.of_type(&"effect_gained").size()).is_equal(1)
	assert_int(F.held_ids(effects, ANA).size()).is_equal(1)
	assert_array(F.held_ids(effects, BO)).is_empty()


func test_at_most_four_states_come_in_one_night_and_the_best_rules_go_first() -> void:
	var activities: Array[HllEffectActivity] = []
	var states: Array[HllEffectState] = []
	var rules: Array[HllEffectRule] = []
	for i in 6:
		activities.append(F.activity(StringName("act_%d" % i)))
		states.append(F.state(StringName("st_%d_a" % i)))
		states.append(F.state(StringName("st_%d_b" % i)))
		rules.append(
			F.rule(
				StringName("rule_%d" % i),
				StringName("act_%d" % i),
				[[StringName("st_%d_a" % i), 1], [StringName("st_%d_b" % i), 1]],
				{"priority": i * 10}
			)
		)
	var effects := F.over(F.registry_of(activities, states, rules))
	for i in 6:
		F.tally(effects, ANA, StringName("act_%d" % i), 1)
	var result := effects.settle(5, 1)
	assert_int(result.of_type(&"effect_gained").size()).is_equal(HllEffectsSettler.MAX_GAINS)
	assert_int(result.of_type(&"effect_crowded").size()).is_equal(2)
	var crowded: Array[String] = []
	for event in result.of_type(&"effect_crowded"):
		crowded.append(String(event["rule"]))
	crowded.sort()
	assert_array(crowded).is_equal(["rule_0", "rule_1"])


# --- stacking and duration --------------------------------------------------------------


## Gives the baby `s1` by forcing the rule to pick it: a one-outcome-weight rule would be
## invalid content, so two rounds are played until s1 is held.
func _hold_s1(effects: HllEffects, day_start: int = 1) -> void:
	var day := day_start
	while not effects.data.actors[ANA].entries.has(&"s1") and day < day_start + 40:
		F.tally(effects, ANA, &"a", 1)
		effects.settle(day * 7, day)
		day += 1
	assert_bool(effects.data.actors[ANA].entries.has(&"s1")).is_true()


func test_a_new_state_lasts_its_duration() -> void:
	var effects := _one_state({"duration_nights": 2, "max_nights": 3})
	_hold_s1(effects)
	assert_int(effects.data.actors[ANA].entries[&"s1"].nights).is_equal(2)


## Plays three days of one activity. The rule alternates between its two states, so the
## state it gave on day one is given again on day three. A night passes between the days.
## Returns [effects, the state of day one, the events of day three].
func _three_days(props: Dictionary) -> Array:
	var effects := _one_state(props)
	var first: StringName = &""
	var last: Array[Dictionary] = []
	for day in 3:
		F.tally(effects, ANA, &"a", 1)
		var result := effects.settle(7, day + 1)
		if day == 0:
			first = result.of_type(&"effect_gained")[0]["state"]
		last = result.events
		if day < 2:
			effects.night_passed()
	return [effects, first, last]


func _stacking_event(last: Array[Dictionary], state_id: StringName) -> Dictionary:
	for event in last:
		if event.get("state") == state_id and String(event["type"]).begins_with("effect_"):
			return event
	return {}


func test_intensify_adds_a_level_and_restarts_the_clock() -> void:
	var run := _three_days(
		{"stacking": HllEffectState.Stacking.INTENSIFY, "duration_nights": 3, "max_nights": 3}
	)
	var event := _stacking_event(run[2], run[1])
	assert_str(String(event["type"])).is_equal("effect_intensified")
	assert_int(event["level"]).is_equal(2)
	assert_int(event["nights"]).is_equal(3)


func test_refresh_restarts_the_clock_without_adding_a_level() -> void:
	var run := _three_days(
		{"stacking": HllEffectState.Stacking.REFRESH, "duration_nights": 3, "max_nights": 3}
	)
	var event := _stacking_event(run[2], run[1])
	assert_str(String(event["type"])).is_equal("effect_refreshed")
	assert_int(event["level"]).is_equal(1)
	assert_int(event["nights"]).is_equal(3)


func test_extend_adds_nights_up_to_the_maximum() -> void:
	var run := _three_days(
		{"stacking": HllEffectState.Stacking.EXTEND, "duration_nights": 3, "max_nights": 5}
	)
	var event := _stacking_event(run[2], run[1])
	assert_str(String(event["type"])).is_equal("effect_extended")
	assert_int(event["nights"]).is_equal(4)
	assert_int(event["level"]).is_equal(1)


func test_ignore_leaves_a_held_state_alone() -> void:
	var run := _three_days(
		{"stacking": HllEffectState.Stacking.IGNORE, "duration_nights": 3, "max_nights": 3}
	)
	var event := _stacking_event(run[2], run[1])
	assert_str(String(event["type"])).is_equal("effect_ignored")
	var effects: HllEffects = run[0]
	assert_int(effects.data.actors[ANA].entries[run[1]].nights).is_equal(1)


func test_a_baby_never_holds_more_than_the_limit_of_states() -> void:
	var count := HllEffectsData.MAX_ACTIVE + 3
	var activities: Array[HllEffectActivity] = []
	var states: Array[HllEffectState] = []
	var rules: Array[HllEffectRule] = []
	for i in count:
		activities.append(F.activity(StringName("act_%d" % i)))
		states.append(F.state(StringName("st_%d_a" % i), {"duration_nights": 3, "max_nights": 5}))
		states.append(F.state(StringName("st_%d_b" % i), {"duration_nights": 3, "max_nights": 5}))
		rules.append(
			F.rule(
				StringName("rule_%d" % i),
				StringName("act_%d" % i),
				[[StringName("st_%d_a" % i), 1], [StringName("st_%d_b" % i), 1]]
			)
		)
	var effects := F.over(F.registry_of(activities, states, rules))
	var ignored := 0
	for day in 12:
		for i in 4:
			F.tally(effects, ANA, StringName("act_%d" % ((day * 4 + i) % count)), 1)
		ignored += effects.settle(5, day + 1).of_type(&"effect_ignored").size()
		assert_int(effects.data.actors[ANA].order.size()).is_less_equal(HllEffectsData.MAX_ACTIVE)
	assert_int(effects.data.actors[ANA].order.size()).is_equal(HllEffectsData.MAX_ACTIVE)
	assert_int(ignored).is_greater(0)


func test_a_played_night_spends_a_night_and_the_state_expires() -> void:
	var effects := _one_state({"duration_nights": 2, "max_nights": 3})
	_hold_s1(effects)
	var first := effects.night_passed()
	assert_int(first.of_type(&"effect_used").size()).is_greater_equal(1)
	var entry: HllEffectsData.Entry = effects.data.actors[ANA].entries[&"s1"]
	assert_int(entry.nights).is_equal(1)
	var second := effects.night_passed()
	assert_bool(effects.data.actors[ANA].entries.has(&"s1")).is_false()
	var expired := second.of_type(&"effect_expired")
	assert_bool(expired.any(func(e: Dictionary) -> bool: return e["state"] == &"s1")).is_true()
	assert_str(String(expired[0]["line"])).is_not_empty()


func test_a_household_event_ends_the_states_that_list_it() -> void:
	var effects := _one_state({"reset_on": [&"caught_sunset"]})
	_hold_s1(effects)
	assert_array(effects.reset_on(&"other_event").events).is_empty()
	var result := effects.reset_on(&"caught_sunset")
	(
		assert_bool(
			result.of_type(&"effect_reset").any(
				func(e: Dictionary) -> bool: return e["state"] == &"s1"
			)
		)
		. is_true()
	)
	assert_bool(effects.data.actors[ANA].entries.has(&"s1")).is_false()


# --- counterplay ------------------------------------------------------------------------


func test_a_cure_activity_removes_the_state_at_once() -> void:
	var effects := _one_state(
		{"cures": [&"cure_me"], "cure_nights": 0, "duration_nights": 3, "max_nights": 3}
	)
	_hold_s1(effects)
	var result := effects.record(ANA, &"cure_me", 1)
	assert_int(result.of_type(&"effect_cured").size()).is_equal(1)
	assert_bool(effects.data.actors[ANA].entries.has(&"s1")).is_false()
	assert_str(String(result.of_type(&"effect_cured")[0]["line"])).is_not_empty()


func test_an_easing_activity_takes_nights_off_before_curing() -> void:
	var effects := _one_state(
		{"cures": [&"cure_me"], "cure_nights": 1, "duration_nights": 3, "max_nights": 3}
	)
	_hold_s1(effects)
	var result := effects.record(ANA, &"cure_me", 1)
	assert_int(result.of_type(&"effect_eased").size()).is_equal(1)
	assert_int(effects.data.actors[ANA].entries[&"s1"].nights).is_equal(2)
	effects.record(ANA, &"cure_me", 1)
	var last := effects.record(ANA, &"cure_me", 1)
	assert_int(last.of_type(&"effect_cured").size()).is_equal(1)


func test_an_unrelated_activity_cures_nothing() -> void:
	var effects := _one_state({"cures": [&"cure_me"]})
	_hold_s1(effects)
	var result := effects.record(ANA, &"a", 1)
	assert_array(result.events).is_empty()
	assert_bool(effects.data.actors[ANA].entries.has(&"s1")).is_true()


# --- combos, skills, battle -------------------------------------------------------------


## Content where a gives s1 or s2 and the combo c fuses them.
func _combo_effects(combo_props: Dictionary = {}) -> HllEffects:
	var registry := F.small_registry({"skills": [&"binky_blast"]})
	registry.add(
		HllEffectsContent.KIND_STATE,
		F.state(&"c", F.merged({"fuses": [&"s1", &"s2"], "skills": [&"sock_slam"]}, combo_props))
	)
	registry.add(HllEffectsContent.KIND_MOVE, HllEffectsBattle.shared().moves()[&"binky_blast"])
	registry.add(HllEffectsContent.KIND_MOVE, HllEffectsBattle.shared().moves()[&"sock_slam"])
	return F.over(registry)


func _hold_both(effects: HllEffects) -> void:
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	for id: StringName in [&"s1", &"s2"]:
		var entry := HllEffectsData.Entry.new()
		entry.id = id
		entry.level = 2
		entry.nights = 2
		held.order.append(id)
		held.entries[id] = entry


func test_two_held_parts_form_a_combo_state_that_takes_their_skills() -> void:
	var effects := _combo_effects()
	_hold_both(effects)
	assert_array(F.held_ids(effects, ANA)).is_equal([&"c", &"s1", &"s2"])
	assert_array(effects.skills(ANA)).is_equal([&"sock_slam"])


func test_losing_one_part_ends_the_combo_and_returns_the_other_skill() -> void:
	var effects := _combo_effects()
	_hold_both(effects)
	effects.data.actors[ANA].drop(&"s2")
	assert_array(F.held_ids(effects, ANA)).is_equal([&"s1"])
	assert_array(effects.skills(ANA)).is_equal([&"binky_blast"])


func test_a_combo_takes_the_lower_level_and_the_fewer_nights() -> void:
	var effects := _combo_effects()
	_hold_both(effects)
	effects.data.actors[ANA].entries[&"s2"].level = 1
	effects.data.actors[ANA].entries[&"s2"].nights = 1
	for item in effects.active(ANA):
		if item["id"] == &"c":
			assert_int(item["level"]).is_equal(1)
			assert_int(item["nights"]).is_equal(1)
			assert_bool(item["combo"]).is_true()


func test_a_combo_without_skills_leaves_the_parts_their_own() -> void:
	var effects := _combo_effects({"skills": []})
	_hold_both(effects)
	assert_array(effects.skills(ANA)).is_equal([&"binky_blast"])


func test_settling_announces_a_new_combo_once() -> void:
	var effects := _combo_effects()
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var entry := HllEffectsData.Entry.new()
	entry.id = &"s1"
	entry.level = 1
	entry.nights = 2
	held.order.append(&"s1")
	held.entries[&"s1"] = entry
	var found := false
	for day in 30:
		F.tally(effects, ANA, &"a", 2)
		var result := effects.settle(day, day)
		if not result.of_type(&"effect_combo").is_empty():
			found = true
			assert_str(String(result.of_type(&"effect_combo")[0]["line"])).is_not_empty()
			assert_array(effects.settle(day, day + 1).of_type(&"effect_combo")).is_empty()
			break
	assert_bool(found).is_true()


func test_the_tier_a_level_earns_picks_the_skill() -> void:
	var registry := F.small_registry({"skills": [&"binky_blast", &"sock_slam"]})
	registry.add(HllEffectsContent.KIND_MOVE, HllEffectsBattle.shared().moves()[&"binky_blast"])
	registry.add(HllEffectsContent.KIND_MOVE, HllEffectsBattle.shared().moves()[&"sock_slam"])
	var effects := F.over(registry)
	_hold_both(effects)
	effects.data.actors[ANA].entries[&"s1"].level = 1
	effects.data.actors[ANA].entries[&"s2"].level = 3
	assert_array(effects.skills(ANA)).is_equal([&"sock_slam", &"binky_blast"])


func test_at_most_two_skills_are_lent_ranked_by_level() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var wanted: Array = [
		[&"diarrhea", 3], [&"pea_power", 1], [&"giggle_fit", 2], [&"drool_slick", 1]
	]
	for pair: Array in wanted:
		var entry := HllEffectsData.Entry.new()
		entry.id = pair[0]
		entry.level = pair[1]
		entry.nights = 1
		held.order.append(pair[0])
		held.entries[pair[0]] = entry
	var skills := effects.skills(ANA)
	assert_int(skills.size()).is_equal(HllEffectsView.MAX_SKILLS)
	assert_array(skills).is_equal([&"diaper_barrage_deluxe", &"contagious_giggle"])


func test_battle_bonus_adds_hp_and_moves_without_duplicates() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var entry := HllEffectsData.Entry.new()
	entry.id = &"diarrhea"
	entry.level = 2
	entry.nights = 1
	held.order.append(&"diarrhea")
	held.entries[&"diarrhea"] = entry
	var bonus := HllPowerBook.Bonus.new()
	bonus.hp_delta = 5
	bonus.moves = [&"diaper_barrage_deluxe"]
	effects.apply_battle(ANA, bonus)
	assert_int(bonus.hp_delta).is_equal(5 - 12)
	assert_array(bonus.moves).is_equal([&"diaper_barrage_deluxe"])
	effects.apply_battle(&"ghost", bonus)
	assert_int(bonus.hp_delta).is_equal(5 - 12)


func test_the_hp_change_is_kept_in_range() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	for id: StringName in [&"overtired", &"diarrhea", &"teething_rage", &"sugar_high"]:
		var entry := HllEffectsData.Entry.new()
		entry.id = id
		entry.level = 3
		entry.nights = 1
		held.order.append(id)
		held.entries[id] = entry
	var bonus := HllPowerBook.Bonus.new()
	effects.apply_battle(ANA, bonus)
	assert_int(bonus.hp_delta).is_equal(-HllEffectsView.HP_LIMIT)


# --- modifiers --------------------------------------------------------------------------


func test_without_states_every_modifier_is_neutral() -> void:
	var effects := F.shipped([ANA])
	var mods := effects.modifiers(ANA)
	assert_float(mods["noise"]).is_equal(1.0)
	assert_float(mods["suspicion"]).is_equal(1.0)
	assert_float(mods["cry"]).is_equal(1.0)
	assert_float(mods["drain"][&"rest"]).is_equal(0.0)
	assert_float(effects.modifiers(&"ghost")["noise"]).is_equal(1.0)


func test_states_change_the_modifiers_by_level() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var entry := HllEffectsData.Entry.new()
	entry.id = &"gassy"
	entry.level = 2
	entry.nights = 1
	held.order.append(&"gassy")
	held.entries[&"gassy"] = entry
	var mods := effects.modifiers(ANA)
	assert_float(mods["noise"]).is_equal_approx(1.7, 0.0001)
	assert_float(mods["suspicion"]).is_equal_approx(1.2, 0.0001)


func test_modifiers_are_clamped() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	for id: StringName in [&"giggle_fit", &"gassy", &"turbo_toot", &"teething_rage", &"overtired"]:
		var entry := HllEffectsData.Entry.new()
		entry.id = id
		entry.level = 3
		entry.nights = 1
		held.order.append(id)
		held.entries[id] = entry
	var mods := effects.modifiers(ANA)
	assert_float(mods["noise"]).is_less_equal(HllEffectsView.NOISE_RANGE.y)
	assert_float(mods["cry"]).is_less_equal(HllEffectsView.CRY_RANGE.y)
	assert_float(mods["drain"][&"rest"]).is_less_equal(HllEffectsView.DRAIN_LIMIT)


func test_the_household_average_covers_every_baby() -> void:
	var effects := F.shipped([ANA, BO])
	var entry := HllEffectsData.Entry.new()
	entry.id = &"gassy"
	entry.level = 2
	entry.nights = 1
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	held.order.append(&"gassy")
	held.entries[&"gassy"] = entry
	assert_float(effects.modifiers()["noise"]).is_equal_approx(1.35, 0.0001)
	assert_float(effects.modifiers(ANA)["noise"]).is_equal_approx(1.7, 0.0001)
	assert_float(effects.modifiers(BO)["noise"]).is_equal(1.0)


# --- what the player sees ---------------------------------------------------------------


func test_hints_list_undiscovered_rules_until_they_fire() -> void:
	var effects := _small()
	assert_int(effects.hints().size()).is_equal(1)
	assert_str(String(effects.hints()[0]["hint"])).is_equal("Try it.")
	F.tally(effects, ANA, &"a", 2)
	var result := effects.settle(1, 1)
	assert_int(result.of_type(&"effect_discovered").size()).is_equal(1)
	assert_array(effects.hints()).is_empty()
	F.tally(effects, ANA, &"a", 2)
	assert_array(effects.settle(1, 2).of_type(&"effect_discovered")).is_empty()


func test_explain_gives_cause_cost_and_counterplay() -> void:
	var effects := _small()
	F.tally(effects, ANA, &"a", 3)
	effects.settle(1, 1)
	var lines := effects.explain(ANA)
	assert_int(lines.size()).is_equal(4)
	assert_str(lines[1]).is_equal("Why: Because of 3.")
	assert_str(lines[2]).is_equal("Cost: Costs a thing.")
	assert_str(lines[3]).is_equal("Counterplay: Undo it.")
	assert_array(effects.explain(&"ghost")).is_empty()


func test_the_gain_line_names_the_baby_and_uses_the_grammar() -> void:
	var effects := _small()
	F.tally(effects, ANA, &"a", 3)
	var line := String(effects.settle(1, 1).of_type(&"effect_gained")[0]["line"])
	assert_str(line).contains("Ana")
	assert_str(line).contains("opener")
	assert_str(line).contains("closer")
	assert_str(line).not_contains("{baby}")


func test_every_shipped_gain_line_is_filled_in() -> void:
	var effects := F.shipped([ANA])
	var catalogue := HllEffectsCatalogue.shared()
	var rng := HllBattleRng.from_seed(4)
	for id in catalogue.state_ids():
		var line := HllEffectsNarrator.gain_line(
			catalogue, catalogue.state(id), "Ana", effects.data.seen, rng
		)
		assert_str(line).override_failure_message(String(id)).is_not_empty()
		assert_str(line).not_contains("{")
