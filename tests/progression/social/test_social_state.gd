# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The social section as a whole: events, trust gates that grant unlocks and tokens, keepsake
## uses that touch trust, called mentors paid for in tokens, time, the generation change, and
## the saved section.

const STATUS := HllSocialResult.Status
const STORY: StringName = &"story_ep1_day_sock_trail"
const FOE: StringName = &"foe_sock_monster"

var w: HllSocialSamples.World
var s: HllSocialState


func before_test() -> void:
	w = HllSocialSamples.rich_world()
	s = w.social


func _trust(cause: StringName, a: StringName = &"ana", b: StringName = &"bo") -> HllSocialResult:
	return s.apply_trust(a, &"baby", b, &"baby", cause, HllSocialSamples.event_id(), w.state)


func _use(
	memory_id: StringName, use: StringName, target: String, event: String = ""
) -> HllSocialResult:
	var id := HllSocialSamples.keepsake_of(w, memory_id)
	var event_id := event if not event.is_empty() else HllSocialSamples.event_id()
	return s.use_keepsake(id, use, target, event_id, w.state, w.book)


func _fund(amount: int) -> void:
	var n := 0
	while s.tokens.balance < amount:
		n += 1
		s.tokens.grant(1, "fund_%d" % n, w.state.day_index)


func _spend(id: StringName, arg: String, phase: Phase.Id = Phase.Id.DAY) -> HllSocialResult:
	return s.spend_token(id, arg, &"ana", phase, HllSocialSamples.event_id(), w.state)


func _mentor(actor: StringName = &"gran", bond: int = 80) -> void:
	s.mentors.adopt(actor, 1, bond, 1, 5, &"grumpy_grandpa")


func test_a_real_event_earns_a_token_with_a_funny_line() -> void:
	var event := HllMemoryEvents.from_battle_result({"outcome": &"won"}, &"lint_goblin", 1, 1)
	var results := s.observe(event, w.state, w.book)
	var tokens: Array[HllSocialResult] = []
	for result in results:
		if result.data["kind"] == "token":
			tokens.append(result)
	assert_int(tokens.size()).is_equal(1)
	assert_str(tokens[0].line).contains("1")
	assert_str(tokens[0].line).contains("fight against a new foe")
	assert_int(s.tokens.balance).is_equal(1)


func test_the_same_event_twice_earns_once() -> void:
	var event := HllMemoryEvents.from_battle_result({"outcome": &"won"}, &"lint_goblin", 1, 1)
	s.observe(event, w.state, w.book)
	assert_array(s.observe(event, w.state, w.book)).is_empty()
	assert_int(s.tokens.balance).is_equal(1)


func test_a_new_memory_makes_a_keepsake_with_a_line() -> void:
	var before := s.keepsakes.items.size()
	var event := HllMemoryEvents.from_friendship(&"gnome", 1, 1)
	w.book.ingest(event, w.state)
	var results := s.observe(event, w.state, w.book)
	assert_int(s.keepsakes.items.size()).is_equal(before + 1)
	var made := results.filter(func(r: HllSocialResult) -> bool: return r.data.has("made"))
	assert_int(made.size()).is_equal(1)
	assert_str(made[0].line).is_not_empty()


func test_trust_changes_with_a_cause_a_line_and_a_relationship_made_on_demand() -> void:
	var result := _trust(&"shared_snack")
	assert_bool(result.ok()).is_true()
	assert_str(result.line).contains("+6")
	assert_str(result.line).contains("Ana")
	assert_int(s.trust.value_of(&"ana", &"bo")).is_equal(31)
	var bad := _trust(&"pulled_tail")
	assert_int(bad.status).is_equal(STATUS.NOT_ALLOWED)
	assert_str(bad.line).is_not_empty()


func test_a_duplicate_trust_event_is_answered_without_a_new_line() -> void:
	var first := s.apply_trust(&"ana", &"baby", &"bo", &"baby", &"shared_snack", "t_dup", w.state)
	var again := s.apply_trust(&"ana", &"baby", &"bo", &"baby", &"shared_snack", "t_dup", w.state)
	assert_bool(first.ok()).is_true()
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_str(again.line).is_empty()
	assert_int(s.trust.value_of(&"ana", &"bo")).is_equal(31)


func test_a_gate_that_opens_grants_its_unlock_and_earns_a_token_once() -> void:
	_trust(&"shared_snack")
	var before := _trust(&"shared_snack")
	assert_int(s.trust.value_of(&"ana", &"bo")).is_equal(37)
	assert_bool(before.data.has("notes")).is_false()
	var opener := _trust(&"covered_for")
	assert_bool(s.unlocks.is_unlocked(&"gate_team_combos")).is_true()
	assert_int(s.tokens.balance).is_equal(1)
	assert_str("\n".join(opener.data["notes"] as Array)).contains("Team combos")
	assert_bool(s.unlocks == w.unlocks).is_true()
	assert_str(s.unlocks.cause_of(&"gate_team_combos")).is_equal("trust")
	assert_bool(s.unlocks.grant(&"gate_team_combos", "again")).is_false()


func test_a_gate_that_closes_is_reported() -> void:
	for cause: StringName in [&"shared_snack", &"shared_snack", &"covered_for", &"covered_for"]:
		_trust(cause)
		w.state.day_index += 1
	assert_bool(s.trust.is_open(&"ana", &"bo", &"team_combos")).is_true()
	var report: HllSocialResult
	for cause: StringName in [&"told_on", &"stole_a_toy", &"told_on"]:
		w.state.day_index += 1
		report = _trust(cause)
	assert_bool(s.trust.is_open(&"ana", &"bo", &"team_combos")).is_false()
	assert_str("\n".join(report.data.get("notes", []))).contains("Team combos")


func test_restoring_a_memory_through_the_state_reports_a_line() -> void:
	HllSocialSamples.fade_until_restorable(w, STORY)
	var result := _use(STORY, &"restore_memory", String(STORY))
	assert_bool(result.ok()).is_true()
	assert_str(result.line).is_not_empty()
	assert_float(w.book.strength_of(STORY)).is_equal(w.rules.recovery_to)


func test_a_callback_use_grants_the_unlock_of_that_scene() -> void:
	var result := _use(STORY, &"unlock_callback", "sock_reunion")
	assert_bool(result.ok()).is_true()
	assert_bool(s.unlocks.is_unlocked(&"callback_sock_reunion")).is_true()
	assert_str(result.line).is_not_empty()
	var again := _use(&"friend_dog", &"unlock_callback", "sock_reunion")
	assert_int(again.status).is_equal(STATUS.NOT_ALLOWED)
	assert_str(again.line).is_not_empty()


func test_a_bond_use_raises_trust_and_can_open_a_gate() -> void:
	_trust(&"shared_snack")
	var result := _use(STORY, &"boost_bond", "ana|bo")
	assert_bool(result.ok()).is_true()
	assert_int(s.trust.value_of(&"ana", &"bo")).is_equal(39)
	assert_str(result.line).contains("Ana")
	var bad := _use(&"friend_dog", &"boost_bond", "ana")
	assert_int(bad.status).is_equal(STATUS.INVALID)
	var unknown := _use(&"friend_dog", &"boost_bond", "ana|zed")
	assert_int(unknown.status).is_equal(STATUS.UNKNOWN)
	(
		assert_int(
			s.keepsakes.items[String(HllSocialSamples.keepsake_of(w, &"friend_dog"))]["charges"]
		)
		. is_equal(3)
	)


func test_a_spent_keepsake_adds_a_line_about_it() -> void:
	var skill := &"tantrum_wail"
	_trust(&"shared_snack")
	w.state.day_index = 1
	var first := _use(skill, &"boost_bond", "ana|bo")
	w.state.day_index = 3
	var last := _use(skill, &"boost_bond", "ana|bo")
	assert_bool(first.data["spent"]).is_false()
	assert_bool(last.data["spent"]).is_true()
	assert_int((last.data["notes"] as Array).size()).is_greater_equal(1)


func test_an_unknown_use_is_refused_with_a_line() -> void:
	var result := _use(STORY, &"explode", "x")
	assert_int(result.status).is_equal(STATUS.UNKNOWN)
	assert_str(result.line).is_not_empty()


func test_a_mentor_lesson_sets_the_quality_for_the_pupil() -> void:
	_mentor()
	var result := s.mentor_teach(&"gran", &"ana", &"sock_judo", "t_m1", w.state)
	assert_bool(result.ok()).is_true()
	assert_int(w.state.get_q(&"lesson_sock_judo_ana")).is_equal(1)
	assert_str(result.line).contains("Gran")
	assert_str(result.line).contains("Sock Judo")
	var refused := s.mentor_teach(&"gran", &"ana", &"sock_judo", "t_m2", w.state)
	assert_int(refused.status).is_equal(STATUS.TOO_SOON)
	assert_int(w.state.get_q(&"lesson_sock_judo_ana")).is_equal(1)


func test_a_quest_reads_as_a_line_and_finishing_it_pays_tokens() -> void:
	_mentor()
	var offered := s.mentor_quest(&"gran", "t_q1", w.state)
	assert_bool(offered.ok()).is_true()
	assert_str(offered.line).contains("Gran")
	var id: String = offered.data["quest"]
	var goal: Dictionary = s.data.mentors["quest_goals"][s.mentors.quests[id]["goal"]]
	var need: int = s.mentors.quests[id]["need"]
	var done: Array[HllSocialResult] = []
	for i in need:
		var event: Dictionary = {"type": goal["event"], "event_id": HllSocialSamples.event_id()}
		event.merge(goal["match"])
		done = s.observe(event, w.state)
	var finished := done.filter(func(r: HllSocialResult) -> bool: return r.data["kind"] == "quest")
	assert_int(finished.size()).is_equal(1)
	assert_int(s.tokens.balance).is_between(1, 2)
	assert_str(finished[0].line).contains("Gran")
	assert_int(s.mentors.quests.size()).is_equal(0)


func test_a_mentor_assist_reports_what_it_does() -> void:
	_mentor()
	var result := s.mentor_assist(&"gran", "battle_1", "t_a1", w.state)
	assert_bool(result.ok()).is_true()
	assert_str(result.line).contains("shield")
	assert_int(result.data["amount"]).is_greater(0)


func test_force_storylet_costs_tokens_and_sets_a_directive() -> void:
	_fund(3)
	var result := _spend(&"force_storylet", "ep1_day_sock_trail")
	assert_bool(result.ok()).is_true()
	assert_int(s.tokens.balance).is_equal(0)
	assert_str(s.tokens.peek_directive()["storylet"]).is_equal("ep1_day_sock_trail")
	assert_str(result.line).is_not_empty()


func test_a_storylet_that_cannot_be_forced_costs_nothing() -> void:
	_fund(3)
	var unknown := _spend(&"force_storylet", "no_such_storylet")
	assert_int(unknown.status).is_equal(STATUS.NOT_ALLOWED)
	assert_int(s.tokens.balance).is_equal(3)
	assert_dict(s.tokens.peek_directive()).is_empty()
	assert_int(_spend(&"force_storylet", "Bad Id").status).is_equal(STATUS.INVALID)
	assert_int(s.tokens.balance).is_equal(3)


func test_the_game_can_wire_its_own_forcing_check() -> void:
	_fund(3)
	s.storylet_ok = func(id: StringName) -> bool: return id == &"only_this_one"
	assert_int(_spend(&"force_storylet", "ep1_day_sock_trail").status).is_equal(STATUS.NOT_ALLOWED)
	assert_bool(_spend(&"force_storylet", "only_this_one").ok()).is_true()


func test_a_reroll_throws_away_the_offer_once() -> void:
	_fund(3)
	var result := _spend(&"reroll", "offer_a")
	assert_bool(result.ok()).is_true()
	assert_int(s.tokens.balance).is_equal(2)
	assert_str(s.tokens.take_directive()["avoid"]).is_equal("offer_a")
	var again := _spend(&"reroll", "offer_a")
	assert_int(again.status).is_equal(STATUS.NOT_ALLOWED)
	assert_int(s.tokens.balance).is_equal(2)


func test_spending_with_too_few_tokens_or_the_wrong_phase_is_refused_with_a_line() -> void:
	var poor := _spend(&"reroll", "offer_a")
	assert_int(poor.status).is_equal(STATUS.INSUFFICIENT)
	assert_str(poor.line).is_not_empty()
	_fund(3)
	assert_int(_spend(&"reroll", "offer_a", Phase.Id.NIGHT).status).is_equal(STATUS.WRONG_PHASE)
	assert_int(s.tokens.balance).is_equal(3)


func test_calling_a_mentor_skips_their_cooldown_and_costs_tokens() -> void:
	_mentor()
	s.mentor_teach(&"gran", &"ana", &"sock_judo", "t_c1", w.state)
	_fund(4)
	var called := _spend(&"call_mentor", "gran|teach|sock_judo")
	assert_bool(called.ok()).is_true()
	assert_int(s.tokens.balance).is_equal(2)
	assert_int(s.mentors.lesson_level(&"ana", &"sock_judo")).is_equal(2)
	assert_int(w.state.get_q(&"lesson_sock_judo_ana")).is_equal(2)
	assert_str(called.line).contains("Gran")


func test_a_called_mentor_can_give_a_second_helping_hand() -> void:
	_mentor()
	_fund(2)
	assert_bool(s.mentor_assist(&"gran", "battle_1", "t_h1", w.state).ok()).is_true()
	var second := _spend(&"call_mentor", "gran|assist|battle_1")
	assert_bool(second.ok()).is_true()
	assert_int(second.data["amount"]).is_greater(0)
	assert_int(s.tokens.balance).is_equal(0)


func test_a_called_mentor_can_set_a_quest_at_once() -> void:
	_mentor()
	s.mentor_quest(&"gran", "t_k1", w.state)
	w.state.day_index = 2
	s.mentors.quests.clear()
	_fund(2)
	var called := _spend(&"call_mentor", "gran|quest")
	assert_bool(called.ok()).is_true()
	assert_str(called.data["text"]).is_not_empty()


func test_a_call_that_fails_costs_nothing() -> void:
	_mentor()
	_fund(4)
	var before := s.to_dict()
	assert_int(_spend(&"call_mentor", "gran|teach|dog_talk").status).is_equal(STATUS.NOT_ALLOWED)
	assert_int(_spend(&"call_mentor", "nobody|quest").status).is_equal(STATUS.FADED)
	assert_int(_spend(&"call_mentor", "gran").status).is_equal(STATUS.INVALID)
	assert_int(_spend(&"call_mentor", "gran|dance").status).is_equal(STATUS.UNKNOWN)
	assert_int(s.tokens.balance).is_equal(4)
	assert_array(s.to_dict()["tokens"]["spent_generation"].keys()).is_empty()
	assert_dict(s.to_dict()["mentors"]).is_equal(before["mentors"])


func test_a_faded_mentor_cannot_be_called() -> void:
	_mentor(&"gran", 0)
	for i in 8:
		s.end_season(w.state)
	_fund(3)
	var result := _spend(&"call_mentor", "gran|quest")
	assert_int(result.status).is_equal(STATUS.FADED)
	assert_int(s.tokens.balance).is_equal(3)


func test_the_season_that_fades_a_mentor_says_goodbye() -> void:
	_mentor(&"gran", 0)
	var goodbyes := 0
	for i in 10:
		for result in s.end_season(w.state):
			goodbyes += 1
			assert_str(result.line).contains("Gran")
	assert_int(goodbyes).is_equal(1)


func test_a_day_passes_with_lines_for_what_happened() -> void:
	_mentor()
	var offered := s.mentor_quest(&"gran", "t_d1", w.state)
	var spent_id := String(HllSocialSamples.keepsake_of(w, &"tantrum_wail"))
	s.keepsakes.items[spent_id]["charges"] = 0
	w.state.day_index = 20
	var results := s.end_day(w.state, w.book)
	var kinds: Array = results.map(func(r: HllSocialResult) -> String: return r.data["kind"])
	assert_array(kinds).contains(["keepsake", "quest"])
	assert_bool(s.keepsakes.items.has(spent_id)).is_false()
	assert_bool(s.mentors.quests.has(offered.data["quest"])).is_false()


func test_the_generation_changes_with_heirlooms_mentors_and_fresh_tokens() -> void:
	_trust(&"shared_snack")
	_trust(&"covered_for")
	_fund(5)
	s.tokens.set_force(&"ep1_day_sock_trail", 1)
	var adults: Array[StringName] = [&"ana", &"bo"]
	var result := s.next_generation(w.book, adults, 2, w.state)
	assert_bool(result.ok()).is_true()
	assert_int(s.generation).is_equal(2)
	assert_int(s.keepsakes.generation).is_equal(2)
	assert_int((result.data["kept"] as Array).size()).is_equal(3)
	assert_array(result.data["adopted"]).contains_exactly(["ana", "bo"])
	assert_bool(s.mentors.has_mentor(&"ana")).is_true()
	assert_int(s.mentors.mentors["ana"]["from_generation"]).is_equal(1)
	assert_int(s.mentors.mentors["ana"]["bond"]).is_equal(39)
	assert_int(s.tokens.balance).is_equal(0)
	assert_dict(s.trust.relations).is_empty()
	assert_str(result.line).is_not_empty()
	assert_array(result.data["notes"]).has_size(2)


func test_a_generation_change_refuses_a_generation_that_is_not_later() -> void:
	var before := s.to_dict()
	var none: Array[StringName] = []
	assert_int(s.next_generation(w.book, none, 1, w.state).status).is_equal(STATUS.INVALID)
	assert_int(s.next_generation(w.book, none, 10000, w.state).status).is_equal(STATUS.INVALID)
	assert_dict(s.to_dict()).is_equal(before)


func test_an_adult_who_is_already_a_mentor_is_reported_not_adopted_twice() -> void:
	_mentor(&"gran")
	var adults: Array[StringName] = [&"gran", &"ana"]
	var result := s.next_generation(w.book, adults, 2, w.state)
	assert_array(result.data["adopted"]).contains_exactly(["ana"])
	assert_array(result.data["refused"]).contains_exactly(["gran"])


func test_the_section_saves_validates_and_loads_the_same() -> void:
	_trust(&"shared_snack")
	_mentor()
	s.mentor_quest(&"gran", "t_p1", w.state)
	_use(STORY, &"unlock_callback", "sock_reunion")
	var saved := s.to_dict()
	assert_str(HllSocialState.problem_with(saved, HllSocialSamples.data())).is_empty()
	var loaded := HllSocialState.from_dict(saved, HllSocialSamples.data())
	assert_dict(loaded.to_dict()).is_equal(saved)
	(
		assert_str(
			HllSocialState.problem_with(HllSocialState.empty_dict(), HllSocialSamples.data())
		)
		. is_empty()
	)
	var json := JSON.stringify(saved)
	var revived := HllSaveCodec.revive(JSON.parse_string(json)) as Dictionary
	assert_str(HllSocialState.problem_with(revived, HllSocialSamples.data())).is_empty()
	assert_dict(HllSocialState.from_dict(revived, HllSocialSamples.data()).to_dict()).is_equal(
		saved
	)


func test_a_damaged_section_is_refused_with_a_reason() -> void:
	var data := HllSocialSamples.data()
	var good := s.to_dict()
	assert_str(HllSocialState.problem_with(3, data)).contains("object")
	assert_str(HllSocialState.problem_with({}, data)).is_not_empty()
	var other := good.duplicate(true)
	other["generation"] = 3
	assert_str(HllSocialState.problem_with(other, data)).contains("another generation")
	var broken := good.duplicate(true)
	broken["keepsakes"]["serial"] = 0
	assert_str(HllSocialState.problem_with(broken, data)).contains("counter")
	broken = good.duplicate(true)
	broken["trust"]["relations"] = {"a|b": 1}
	assert_str(HllSocialState.problem_with(broken, data)).is_not_empty()
	broken = good.duplicate(true)
	# A section from before the lines moved to the shared history (D231) is refused.
	broken["lines"] = {"version": 1, "seen": {}}
	assert_str(HllSocialState.problem_with(broken, data)).is_not_empty()


func test_fuzzed_sections_never_load_unless_valid() -> void:
	var rng := HllTestRng.new(85)
	var good := s.to_dict()
	var data := HllSocialSamples.data()
	for i in 200:
		var broken := good.duplicate(true)
		broken[rng.pick(broken.keys())] = HllFuzz.random_variant(rng, 2)
		if HllSocialState.problem_with(broken, data).is_empty():
			var loaded := HllSocialState.from_dict(broken, data)
			assert_str(HllSocialState.problem_with(loaded.to_dict(), data)).is_empty()


func test_a_hundred_seeded_campaigns_play_the_same_twice_and_stay_valid() -> void:
	for run in 6:
		var first := _play(100 + run)
		var second := _play(100 + run)
		assert_dict(first).is_equal(second)
		assert_str(HllSocialState.problem_with(first, HllSocialSamples.data())).is_empty()


## A seeded random campaign of mixed host actions. Returns the final section.
func _play(p_seed: int) -> Dictionary:
	var world := HllSocialSamples.rich_world(p_seed)
	var social := world.social
	var rng := HllTestRng.new(p_seed)
	var actors: Array[StringName] = [&"ana", &"bo", &"cy"]
	var causes: Array = social.data.trust["causes"].keys()
	causes.sort()
	social.mentors.adopt(&"gran", 1, 70, 1, p_seed)
	var memories: Array = world.book.records.keys()
	memories.sort()
	var phases: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN]
	for step in 250:
		var event_id := "t_play_%d" % step
		var a: StringName = rng.pick(actors)
		var b: StringName = rng.pick(actors)
		match rng.int_in(0, 9):
			0, 1:
				social.apply_trust(a, &"baby", b, &"baby", rng.pick(causes), event_id, world.state)
			2:
				var keepsake: String = (
					rng.pick(social.keepsakes.items.keys())
					if not social.keepsakes.items.is_empty()
					else "keepsake_1"
				)
				social.use_keepsake(
					StringName(keepsake),
					rng.pick([&"boost_bond", &"unlock_callback"]),
					"%s|%s" % [a, b],
					event_id,
					world.state,
					world.book
				)
			3:
				social.mentor_teach(
					&"gran",
					a,
					rng.pick([&"sock_judo", &"nap_tactics"]),
					event_id,
					world.state,
					rng.chance(0.2)
				)
			4:
				social.mentor_quest(&"gran", event_id, world.state, rng.chance(0.2))
			5:
				social.mentor_assist(
					&"gran", "b_%d" % (step >> 4), event_id, world.state, rng.chance(0.2)
				)
			6:
				social.spend_token(
					rng.pick([&"reroll", &"force_storylet", &"call_mentor"]),
					"ep1_day_sock_trail",
					a,
					rng.pick(phases),
					event_id,
					world.state
				)
			7:
				var event := HllMemoryEvents.from_battle_result(
					{"outcome": &"won"},
					StringName("foe_%d" % rng.int_in(0, 9)),
					world.state.day_index,
					1
				)
				world.book.ingest(event, world.state)
				social.observe(event, world.state, world.book)
			8:
				HllSocialSamples.days(world, 1)
			_:
				social.end_season(world.state)
		assert_int(social.tokens.balance).is_between(0, 9)
		assert_int(social.keepsakes.items.size()).is_less_equal(24)
		for key: String in social.trust.relations:
			assert_int(social.trust.relations[key]["value"]).is_between(0, 100)
	return social.to_dict()
