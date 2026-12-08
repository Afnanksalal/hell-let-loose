# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Story tokens: earning from notable actions without farming, spending with limits, the
## directives that steer the story, and the saved section.

const STATUS := HllSocialResult.Status
const DAY := Phase.Id.DAY
const NIGHT := Phase.Id.NIGHT

var data: HllSocialData
var tokens: HllStoryTokens


func before_test() -> void:
	data = HllSocialSamples.data()
	tokens = HllStoryTokens.new(data)


func _win(enemy: String) -> Dictionary:
	return {
		"type": "battle_end",
		"event_id": HllSocialSamples.event_id(),
		"enemy": enemy,
		"outcome": "won",
	}


func _secret(name: String) -> Dictionary:
	return {"type": "secret_found", "event_id": HllSocialSamples.event_id(), "secret": name}


func _fund(amount: int) -> void:
	var day := 1
	while tokens.balance < amount:
		tokens.grant(1, "fund_%d" % day, day)
		day += 1


func _spend(id: StringName, phase: Phase.Id = DAY, day: int = 1) -> HllSocialResult:
	var event_id := HllSocialSamples.event_id()
	var refusal := tokens.check_spend(id, phase, day, event_id)
	if refusal != null:
		return refusal
	tokens.commit_spend(id, day, event_id)
	return HllSocialResult.success()


func test_a_notable_action_earns_a_token() -> void:
	var earned := tokens.earn(_win("sock_monster"), 1)
	assert_bool(earned.ok()).is_true()
	assert_int(earned.data["awarded"]).is_equal(1)
	assert_array(earned.data["rules"]).contains_exactly(["first_win_over_foe"])
	assert_int(tokens.balance).is_equal(1)


func test_a_rule_pays_once_per_thing() -> void:
	tokens.earn(_win("sock_monster"), 1)
	var again := tokens.earn(_win("sock_monster"), 2)
	assert_int(again.status).is_equal(STATUS.NOTHING_TO_DO)
	assert_int(tokens.balance).is_equal(1)
	assert_bool(tokens.earn(_win("lint_goblin"), 2).ok()).is_true()
	assert_int(tokens.balance).is_equal(2)


func test_different_notable_actions_pay_different_amounts() -> void:
	assert_int(tokens.earn(_secret("loose_tile"), 1).data["awarded"]).is_equal(2)
	var boss := {"type": "boss_defeated", "event_id": "t_boss_1", "boss": "bath_tub_titan"}
	assert_int(tokens.earn(boss, 2).data["awarded"]).is_equal(3)
	assert_int(tokens.balance).is_equal(5)


func test_an_event_id_counts_once() -> void:
	var event := _win("sock_monster")
	assert_bool(tokens.earn(event, 1).ok()).is_true()
	var again := tokens.earn(event, 1)
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_bool(again.duplicate).is_true()


func test_the_day_pays_only_so_many_and_a_held_back_reward_is_not_used_up() -> void:
	tokens.earn(_secret("a"), 1)
	tokens.earn(_secret("b"), 1)
	assert_int(tokens.balance).is_equal(4)
	var held := _secret("c")
	var blocked := tokens.earn(held, 1)
	assert_int(blocked.status).is_equal(STATUS.LIMIT)
	assert_int(tokens.balance).is_equal(4)
	var tomorrow := tokens.earn(held, 2)
	assert_bool(tomorrow.ok()).is_true()
	assert_int(tokens.balance).is_equal(6)


func test_a_partly_held_back_reward_reports_what_was_clipped() -> void:
	tokens.earn(_secret("a"), 1)
	tokens.earn(_win("x"), 1)
	var boss := {"type": "boss_defeated", "event_id": "t_boss_2", "boss": "gas_giant"}
	var result := tokens.earn(boss, 1)
	assert_bool(result.ok()).is_true()
	assert_int(result.data["awarded"]).is_equal(1)
	assert_int(result.data["clipped"]).is_equal(2)
	assert_int(tokens.earned_today).is_equal(4)


func test_the_purse_holds_only_so_many() -> void:
	var cap := int(data.tokens["balance_cap"])
	for day in range(1, 12):
		tokens.earn(_secret("s%d" % day), day)
		tokens.earn(_secret("t%d" % day), day)
	assert_int(tokens.balance).is_equal(cap)
	var full := tokens.earn(_secret("late"), 20)
	assert_int(full.status).is_equal(STATUS.LIMIT)
	assert_int(tokens.balance).is_equal(cap)
	assert_bool(tokens.earned_keys.has("secret_found|late")).is_false()


func test_events_that_earn_nothing_or_are_malformed_are_refused() -> void:
	(
		assert_int(
			tokens.earn({"type": "household_verb", "event_id": "t_n1", "verb": "hide"}, 1).status
		)
		. is_equal(STATUS.NOTHING_TO_DO)
	)
	assert_int(tokens.earn(_win("x"), -1).status).is_equal(STATUS.INVALID)
	assert_int(tokens.earn({"type": "nap", "event_id": "t_n2"}, 1).status).is_equal(STATUS.INVALID)
	assert_int(tokens.earn({"type": "secret_found", "event_id": "BAD"}, 1).status).is_equal(
		STATUS.INVALID
	)
	assert_int(tokens.earn({"type": "secret_found", "event_id": "t_n3"}, 1).status).is_equal(
		STATUS.NOTHING_TO_DO
	)
	var wrong := {"type": "battle_end", "event_id": "t_n4", "enemy": "x", "outcome": "lost"}
	assert_int(tokens.earn(wrong, 1).status).is_equal(STATUS.NOTHING_TO_DO)
	assert_int(tokens.balance).is_equal(0)


func test_a_fixed_reward_pays_once_and_respects_the_purse() -> void:
	var paid := tokens.grant(2, "quest_1", 3)
	assert_int(paid.data["awarded"]).is_equal(2)
	assert_int(tokens.grant(2, "quest_1", 3).status).is_equal(STATUS.DUPLICATE)
	assert_int(tokens.grant(2, "BAD KEY", 3).status).is_equal(STATUS.INVALID)
	assert_int(tokens.grant(10, "quest_2", 3).status).is_equal(STATUS.INVALID)
	assert_int(tokens.grant(1, "quest_3", -1).status).is_equal(STATUS.INVALID)
	_fund(9)
	var clipped := tokens.grant(2, "quest_4", 3)
	assert_int(clipped.data["awarded"]).is_equal(0)
	assert_int(clipped.data["clipped"]).is_equal(2)


func test_a_spend_checks_cost_phase_and_unknown_names() -> void:
	assert_int(_spend(&"reroll").status).is_equal(STATUS.INSUFFICIENT)
	assert_int(_spend(&"juggle").status).is_equal(STATUS.UNKNOWN)
	_fund(3)
	assert_int(_spend(&"reroll", NIGHT).status).is_equal(STATUS.WRONG_PHASE)
	assert_int(tokens.balance).is_equal(3)
	assert_bool(_spend(&"reroll").ok()).is_true()
	assert_int(tokens.balance).is_equal(2)


func test_a_spend_is_limited_per_day_and_per_generation() -> void:
	_fund(9)
	assert_bool(_spend(&"force_storylet", DAY, 1).ok()).is_true()
	assert_int(_spend(&"force_storylet", DAY, 1).status).is_equal(STATUS.LIMIT)
	assert_bool(_spend(&"force_storylet", DAY, 2).ok()).is_true()
	assert_int(tokens.spent_generation["force_storylet"]).is_equal(2)
	var wide := HllStoryTokens.new(data)
	wide.spent_generation["reroll"] = 20
	wide.balance = 5
	var done := wide.check_spend(&"reroll", DAY, 1, "t_gen_1")
	assert_int(done.status).is_equal(STATUS.LIMIT)
	assert_str(done.reason).contains("generation")


func test_a_spend_event_id_counts_once() -> void:
	_fund(3)
	assert_bool(tokens.check_spend(&"reroll", DAY, 1, "t_s1") == null).is_true()
	tokens.commit_spend(&"reroll", 1, "t_s1")
	var again := tokens.check_spend(&"reroll", DAY, 1, "t_s1")
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_int(tokens.check_spend(&"reroll", DAY, 1, "BAD").status).is_equal(STATUS.INVALID)


func test_forcing_a_storylet_sets_one_directive_for_the_selector() -> void:
	var forced := tokens.set_force(&"ep1_day_sock_trail", 3)
	assert_bool(forced.ok()).is_true()
	assert_dict(tokens.peek_directive()).is_equal(
		{"directive": "force_storylet", "storylet": "ep1_day_sock_trail", "day": 3}
	)
	assert_int(tokens.set_force(&"other", 3).status).is_equal(STATUS.NOTHING_TO_DO)
	assert_int(tokens.set_reroll(&"offer_a", 3).status).is_equal(STATUS.NOTHING_TO_DO)
	var taken := tokens.take_directive()
	assert_str(taken["storylet"]).is_equal("ep1_day_sock_trail")
	assert_dict(tokens.peek_directive()).is_empty()
	assert_dict(tokens.take_directive()).is_empty()
	assert_int(tokens.set_force(&"Bad Id", 3).status).is_equal(STATUS.INVALID)


func test_a_reroll_avoids_the_offer_and_an_offer_is_rerolled_once() -> void:
	var first := tokens.set_reroll(&"offer_a", 3)
	assert_str(first.data["avoid"]).is_equal("offer_a")
	assert_int(first.data["nonce"]).is_equal(1)
	tokens.take_directive()
	assert_int(tokens.set_reroll(&"offer_a", 3).status).is_equal(STATUS.NOT_ALLOWED)
	var second := tokens.set_reroll(&"offer_b", 3)
	assert_int(second.data["nonce"]).is_equal(2)


func test_an_untaken_directive_lapses_the_next_day() -> void:
	tokens.set_force(&"ep1_day_sock_trail", 3)
	tokens.end_day(3)
	assert_dict(tokens.peek_directive()).is_not_empty()
	tokens.end_day(4)
	assert_dict(tokens.peek_directive()).is_empty()


func test_a_generation_change_starts_tokens_and_limits_again() -> void:
	_fund(5)
	_spend(&"reroll")
	tokens.earn(_win("sock_monster"), 1)
	tokens.set_force(&"ep1_day_sock_trail", 3)
	tokens.next_generation()
	assert_int(tokens.balance).is_equal(0)
	assert_dict(tokens.spent_generation).is_empty()
	assert_dict(tokens.earned_keys).is_empty()
	assert_dict(tokens.peek_directive()).is_empty()
	assert_bool(tokens.earn(_win("sock_monster"), 1).ok()).is_true()


func test_every_spend_has_a_stated_use() -> void:
	for id: String in data.tokens["spend"]:
		assert_str(tokens.use_text(StringName(id))).is_not_empty()


func test_the_section_saves_validates_and_loads_the_same() -> void:
	tokens.earn(_win("sock_monster"), 1)
	_fund(4)
	_spend(&"reroll", DAY, 2)
	tokens.set_reroll(&"offer_a", 2)
	var saved := tokens.to_dict()
	assert_str(HllStoryTokens.problem_with(saved, data)).is_empty()
	var loaded := HllStoryTokens.from_dict(saved, data)
	assert_dict(loaded.to_dict()).is_equal(saved)
	assert_str(HllStoryTokens.problem_with(HllStoryTokens.empty_dict(), data)).is_empty()
	assert_int(loaded.set_reroll(&"offer_a", 3).status).is_equal(STATUS.NOTHING_TO_DO)


func test_a_damaged_section_is_refused_with_a_reason() -> void:
	tokens.earn(_win("sock_monster"), 1)
	tokens.set_force(&"ep1_day_sock_trail", 3)
	var good := tokens.to_dict()
	var cases: Array[Array] = [
		[["balance"], 10, "balance"],
		[["balance"], -1, "balance"],
		[["earned_today"], 5, "day allows"],
		[["spent_today"], {"teleport": 1}, "unknown spend"],
		[["spent_generation"], {"teleport": 1}, "unknown spend"],
		[["pending"], {"directive": "explode", "day": 1}, "unknown directive"],
		[["pending"], {"directive": "reroll"}, "no day"],
		[["rerolled_offers"], ["Bad Id"], "rerolled_offers"],
		[["earned_keys"], {"x": -2}, "earned_keys"],
		[["surprise"], 1, "not allowed"],
	]
	for entry in cases:
		var broken := good.duplicate(true)
		var node: Variant = broken
		var path: Array = entry[0]
		for i in path.size() - 1:
			node = node[path[i]]
		node[path[path.size() - 1]] = entry[1]
		assert_str(HllStoryTokens.problem_with(broken, data)).contains(entry[2])


func test_fuzzed_sections_never_load_unless_valid() -> void:
	tokens.earn(_win("sock_monster"), 1)
	var rng := HllTestRng.new(74)
	var good := tokens.to_dict()
	for i in 200:
		var broken := good.duplicate(true)
		broken[rng.pick(broken.keys())] = HllFuzz.random_variant(rng, 2)
		if HllStoryTokens.problem_with(broken, data).is_empty():
			var loaded := HllStoryTokens.from_dict(broken, data)
			assert_str(HllStoryTokens.problem_with(loaded.to_dict(), data)).is_empty()


func test_a_seeded_random_history_keeps_every_invariant_and_replays_the_same() -> void:
	var finals: Array[Dictionary] = []
	var spends: Array = data.tokens["spend"].keys()
	spends.sort()
	for run in 2:
		var rng := HllTestRng.new(31)
		var t := HllStoryTokens.new(data)
		for step in 400:
			var day := 1 + (step >> 2)
			match rng.int_in(0, 4):
				0:
					t.earn(_random_event(rng, step), day)
				1:
					t.grant(rng.int_in(0, 3), "g_%d" % step, day)
				2:
					var id: StringName = rng.pick(spends)
					var event_id := "t_h_%d" % step
					if t.check_spend(id, rng.pick([DAY, NIGHT]), day, event_id) == null:
						t.commit_spend(id, day, event_id)
				3:
					t.set_reroll(StringName("offer_%d" % rng.int_in(0, 5)), day)
				_:
					t.end_day(day)
			assert_int(t.balance).is_between(0, 9)
			assert_int(t.earned_today).is_between(0, 4)
			assert_str(HllStoryTokens.problem_with(t.to_dict(), data)).is_empty()
		finals.append(t.to_dict())
	assert_dict(finals[0]).is_equal(finals[1])


func _random_event(rng: HllTestRng, step: int) -> Dictionary:
	var types := ["battle_end", "secret_found", "friendship", "boss_defeated", "chaos_caused"]
	var event := {"type": rng.pick(types), "event_id": "t_re_%d" % step}
	event["outcome"] = "won"
	for field in ["enemy", "secret", "friend", "boss", "act"]:
		event[field] = "n%d" % rng.int_in(0, 6)
	return event
