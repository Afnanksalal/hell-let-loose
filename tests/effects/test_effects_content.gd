# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The shipped effects content (D130 to D136) and the validator that guards it.

const F = preload("res://tests/effects/effects_fixture.gd")


func _shipped() -> HllEffectsCatalogue:
	return HllEffectsCatalogue.shared()


func _problems(registry: HllRegistry) -> Array[String]:
	return HllEffectsValidator.validate(registry)


# --- shipped content --------------------------------------------------------------------


func test_the_shipped_effects_content_is_consistent() -> void:
	assert_array(HllEffectsValidator.validate(HllContent.shared())).is_empty()
	assert_array(HllContent.check()).is_empty()


func test_there_are_at_least_25_activity_rules() -> void:
	assert_int(_shipped().rule_ids().size()).is_greater_equal(25)


func test_there_are_at_least_15_base_states_and_several_combos() -> void:
	var base := 0
	for id in _shipped().state_ids():
		if not _shipped().state(id).is_combo():
			base += 1
	assert_int(base).is_greater_equal(15)
	assert_int(_shipped().combos().size()).is_greater_equal(5)


func test_every_rule_has_at_least_two_different_outcomes_and_a_cause() -> void:
	for id in _shipped().rule_ids():
		var rule := _shipped().rule(id)
		var distinct: Array[StringName] = []
		for state_id in rule.outcome_states:
			if not distinct.has(state_id):
				distinct.append(state_id)
		assert_int(distinct.size()).override_failure_message(String(id)).is_greater_equal(2)
		assert_str(rule.cause_text).override_failure_message(String(id)).is_not_empty()
		assert_str(rule.hint).override_failure_message(String(id)).is_not_empty()


func test_every_state_says_what_it_costs_and_how_to_get_rid_of_it() -> void:
	for id in _shipped().state_ids():
		var state := _shipped().state(id)
		assert_str(state.effect_text).override_failure_message(String(id)).is_not_empty()
		assert_str(state.cost_text).override_failure_message(String(id)).is_not_empty()
		assert_str(state.counter_text).override_failure_message(String(id)).is_not_empty()
		assert_int(state.gain_lines.size()).override_failure_message(String(id)).is_greater_equal(3)
		if not state.is_combo():
			var way_out := state.cures.size() + state.reset_on.size()
			assert_int(way_out).override_failure_message(String(id)).is_greater(0)


func test_every_state_lends_real_moves_and_has_a_duration() -> void:
	var moves := HllEffectsBattle.shared().moves()
	for id in _shipped().state_ids():
		var state := _shipped().state(id)
		assert_int(state.duration_nights).is_between(1, state.max_nights)
		for move_id in state.skills:
			(
				assert_bool(moves.has(move_id))
				. override_failure_message("%s: %s" % [id, move_id])
				. is_true()
			)


func test_the_lent_moves_are_not_enemy_moves_and_have_playable_charts() -> void:
	var enemy_moves: Array[StringName] = []
	for enemy_id in HllBattleData.enemy_ids():
		for move in HllBattleData.enemy(enemy_id).moves:
			enemy_moves.append(move.id)
	var tables := HllEffectsBattle.shared()
	for id in _shipped().state_ids():
		for move_id in _shipped().state(id).skills:
			var move := tables.moves()[move_id] as HllMove
			assert_bool(enemy_moves.has(move_id)).is_false()
			assert_int(move.chart.size()).is_greater_equal(4)
			for note: Dictionary in move.chart:
				assert_int(int(note["lane"])).is_between(0, 3)
				assert_float(float(note["beat"])).is_between(0.0, move.length_beats - 0.01)


func test_combo_states_fuse_two_known_base_states_with_their_own_skill() -> void:
	for combo in _shipped().combos():
		assert_int(combo.fuses.size()).is_equal(2)
		assert_bool(combo.skills.is_empty()).override_failure_message(String(combo.id)).is_false()
		for part in combo.fuses:
			assert_object(_shipped().state(part)).is_not_null()
			assert_bool(_shipped().state(part).is_combo()).is_false()


func test_the_effect_skills_are_in_the_battle_tables_with_their_statuses() -> void:
	var tables := HllEffectsBattle.shared()
	for id in _shipped().state_ids():
		for move_id in _shipped().state(id).skills:
			assert_bool(tables.moves().has(move_id)).is_true()
			assert_bool(tables.is_skill(move_id)).is_true()
			var status_id: StringName = (tables.moves()[move_id] as HllMove).status_id
			assert_bool(status_id == &"" or tables.statuses().has(status_id)).is_true()


func test_the_shipped_battle_content_is_left_exactly_as_it_was() -> void:
	assert_int(HllBattleData.baby_move_ids().size()).is_equal(8)
	assert_int(HllBattleData.combos().size()).is_equal(3)
	assert_int(HllBattleData.statuses().size()).is_equal(5)
	assert_bool(HllBattleData.all_moves().has(&"diaper_barrage")).is_false()
	assert_bool(HllEffectsBattle.shared().is_skill(&"binky_blast")).is_false()


func test_the_team_combos_use_effect_skills_the_engine_knows() -> void:
	var tables := HllEffectsBattle.shared()
	var found := 0
	for combo in tables.combos():
		if combo.id in [&"jet_and_barrage", &"cape_and_bark", &"giggle_and_gnaw"]:
			found += 1
			assert_bool(tables.moves().has(combo.move_a)).is_true()
			assert_bool(tables.moves().has(combo.move_b)).is_true()
	assert_int(found).is_equal(3)
	assert_int(tables.combos().size()).is_equal(HllBattleData.combos().size() + 3)


func test_the_localization_catalogue_covers_the_effects_content() -> void:
	var texts := HllContent.shared().source_texts()
	assert_bool(texts.has("effect_state.diarrhea.name")).is_true()
	assert_bool(texts.has("effect_rule.milk_marathon.cause")).is_true()
	assert_bool(texts.has("effect_grammar.narration.opener_0")).is_true()
	assert_bool(texts.has("effect_state.diarrhea.gain_0")).is_true()
	var locale := HllContent.locale()
	for key: String in texts:
		if key.begins_with("effect_"):
			assert_bool(locale.has(key)).override_failure_message(key).is_true()


func test_the_milk_marathon_leads_to_the_diaper_throwing_state() -> void:
	var rule := _shipped().rule(&"milk_marathon")
	assert_array(rule.outcome_states).contains([&"diarrhea"])
	assert_array(_shipped().state(&"diarrhea").skills).contains([&"diaper_barrage"])
	assert_array(_shipped().state(&"gassy").skills).contains([&"fart_jetpack"])


func test_activities_map_household_verbs() -> void:
	var milk := _shipped().activities_for(&"feed", &"")
	assert_int(milk.size()).is_equal(1)
	assert_str(String(milk[0].id)).is_equal("drank_milk")
	var toy := _shipped().activities_for(&"take", &"toy")
	assert_str(String(toy[0].id)).is_equal("played_with_toy")
	var cookie := _shipped().activities_for(&"take", &"cookie")
	assert_str(String(cookie[0].id)).is_equal("raided_cookie_jar")
	assert_array(_shipped().activities_for(&"climb", &"")).is_empty()
	assert_array(_shipped().activities_for(&"take", &"flashlight")).is_empty()


# --- the validator ----------------------------------------------------------------------


func test_a_small_valid_content_set_passes() -> void:
	assert_array(_problems(F.small_registry())).is_empty()


func test_a_rule_with_a_single_outcome_is_rejected() -> void:
	var registry := F.registry_of(
		[F.activity(&"a")] as Array[HllEffectActivity],
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 1]])] as Array[HllEffectRule]
	)
	assert_array(_problems(registry)).contains(
		["effect_rule 'r1': needs at least two different outcomes"]
	)


func test_a_state_no_rule_gives_is_rejected() -> void:
	var registry := F.small_registry()
	registry.add(HllEffectsContent.KIND_STATE, F.state(&"orphan"))
	assert_array(_problems(registry)).contains(["effect_state 'orphan': no rule gives it"])


func test_a_state_without_counterplay_is_rejected() -> void:
	var registry := F.small_registry({"cures": []})
	var problems := _problems(registry)
	assert_array(problems).contains(["effect_state 's1': has no counterplay (cures or reset_on)"])


func test_a_reset_event_counts_as_counterplay() -> void:
	var registry := F.small_registry({"cures": [], "reset_on": [&"caught_sunset"]})
	assert_array(_problems(registry)).is_empty()


func test_a_state_without_cost_or_counter_text_is_rejected() -> void:
	var registry := F.small_registry({"cost_text": ""})
	assert_array(_problems(registry)).contains(
		["effect_state 's1': needs effect, cost, counter and flavor text"]
	)


func test_a_gain_line_must_name_the_baby() -> void:
	var registry := F.small_registry({"gain_lines": ["one", "{baby} two", "{baby} three"]})
	assert_array(_problems(registry)).contains(
		["effect_state 's1': a gain line does not name the baby"]
	)


func test_too_few_gain_lines_are_rejected() -> void:
	var registry := F.small_registry({"gain_lines": ["{baby} one"]})
	assert_array(_problems(registry)).contains(["effect_state 's1': needs 3 to 16 gain lines"])


func test_a_zero_threshold_needs_a_zero_limit() -> void:
	var registry := F.small_registry({}, {"min_amount": 0.0, "max_amount": -1.0})
	assert_array(_problems(registry)).contains(
		["effect_rule 'r1': a threshold of 0 needs a limit of 0 (it means 'did none')"]
	)


func test_a_none_rule_with_a_zero_limit_is_allowed() -> void:
	var registry := F.small_registry({}, {"min_amount": 0.0, "max_amount": 0.0})
	assert_array(_problems(registry)).is_empty()


func test_an_upper_limit_below_the_threshold_is_rejected() -> void:
	var registry := F.small_registry({}, {"min_amount": 3.0, "max_amount": 2.0})
	assert_array(_problems(registry)).contains(
		["effect_rule 'r1': the upper limit is below the threshold"]
	)


func test_a_threshold_above_the_activitys_daily_cap_is_rejected() -> void:
	var registry := F.small_registry({}, {"min_amount": 30.0})
	assert_array(_problems(registry)).contains(
		["effect_rule 'r1': a can never reach the threshold"]
	)


func test_a_weight_that_is_not_positive_is_rejected() -> void:
	var registry := F.registry_of(
		[F.activity(&"a")] as Array[HllEffectActivity],
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 0], [&"s2", 1]])] as Array[HllEffectRule]
	)
	assert_array(_problems(registry)).contains(["effect_rule 'r1': weight 0 is not positive"])


func test_a_rule_that_gives_a_combo_state_is_rejected() -> void:
	var registry := F.small_registry()
	var combo := F.state(&"c1", {"fuses": [&"s1", &"s2"]})
	registry.add(HllEffectsContent.KIND_STATE, combo)
	registry.add(
		HllEffectsContent.KIND_RULE,
		F.rule(&"r2", &"a", [[&"c1", 1], [&"s1", 1]], {"min_amount": 3.0})
	)
	assert_array(_problems(registry)).contains(["effect_rule 'r2': gives the combo state 'c1'"])


func test_a_combo_must_fuse_two_different_states_and_no_pair_twice() -> void:
	var registry := F.small_registry()
	registry.add(HllEffectsContent.KIND_STATE, F.state(&"c1", {"fuses": [&"s1", &"s1"]}))
	assert_array(_problems(registry)).contains(
		["effect_state 'c1': a combo fuses exactly two different states"]
	)
	var twice := F.small_registry()
	twice.add(HllEffectsContent.KIND_STATE, F.state(&"c1", {"fuses": [&"s1", &"s2"]}))
	twice.add(HllEffectsContent.KIND_STATE, F.state(&"c2", {"fuses": [&"s2", &"s1"]}))
	assert_array(_problems(twice)).contains(
		["effect_state 'c2': another combo already fuses s1+s2"]
	)


func test_a_missing_or_short_grammar_is_rejected() -> void:
	var none := F.registry_of(
		[F.activity(&"a")] as Array[HllEffectActivity],
		[F.state(&"s1"), F.state(&"s2")] as Array[HllEffectState],
		[F.rule(&"r1", &"a", [[&"s1", 1], [&"s2", 1]])] as Array[HllEffectRule],
		false
	)
	assert_array(_problems(none)).contains(["effect_grammar: there is no narration grammar"])
	var short := F.small_registry()
	var grammar := (
		short.get_resource(HllEffectsContent.KIND_GRAMMAR, &"narration") as HllEffectGrammar
	)
	grammar.openers = ["only one"]
	assert_array(_problems(short)).contains(["effect_grammar: pool 'opener' needs 6 to 40 entries"])


func test_an_activity_with_an_unknown_verb_or_no_hint_is_rejected() -> void:
	var registry := F.small_registry()
	registry.add(HllEffectsContent.KIND_ACTIVITY, F.activity(&"b", {"verb": &"dance", "hint": ""}))
	var problems := _problems(registry)
	assert_array(problems).contains(["effect_activity 'b': verb 'dance' is not a household verb"])
	assert_array(problems).contains(["effect_activity 'b': has no hint saying how to do it"])


func test_a_state_that_outlasts_its_maximum_is_rejected() -> void:
	var registry := F.small_registry({"duration_nights": 3, "max_nights": 2})
	assert_array(_problems(registry)).contains(["effect_state 's1': lasts longer than its maximum"])


func test_a_reference_to_a_missing_activity_is_a_registry_problem() -> void:
	var registry := F.small_registry({"cures": [&"nothing"]})
	assert_array(registry.validate()).contains(
		["effect_state 's1': cures refers to unknown effect_activity 'nothing'"]
	)


func test_a_skill_with_a_chart_off_the_beat_range_is_rejected() -> void:
	var registry := F.small_registry({"skills": [&"bad_move"]})
	var move := HllMove.new()
	move.id = &"bad_move"
	move.display_name = "Bad"
	move.chart = [{"beat": 9.0, "lane": 7}]
	registry.add(HllEffectsContent.KIND_MOVE, move)
	assert_array(_problems(registry)).contains(
		["effect_state 's1': skill 'bad_move' has a note off the chart"]
	)
