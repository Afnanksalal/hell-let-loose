# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Mentors: adopting adults of earlier generations, strength from bond and presence, seasonal
## fading, lessons, generated quests, fight help, and the saved section.

const STATUS := HllSocialResult.Status

var data: HllSocialData
var mentors: HllMentors


func before_test() -> void:
	data = HllSocialSamples.data()
	mentors = HllMentors.new(data)


func _adopt(actor: StringName = &"gran", bond: int = 80, archetype: StringName = &"") -> void:
	assert_bool(mentors.adopt(actor, 1, bond, 1, 5, archetype).ok()).is_true()


func _event_for(goal_id: String) -> Dictionary:
	var goal: Dictionary = data.mentors["quest_goals"][goal_id]
	var event: Dictionary = {"type": goal["event"], "event_id": HllSocialSamples.event_id()}
	event.merge(goal["match"])
	return event


func _fade(seasons: int) -> void:
	for i in seasons:
		mentors.end_season()


func test_an_adult_of_an_earlier_generation_becomes_a_mentor() -> void:
	var made := mentors.adopt(&"gran", 1, 80, 3, 5, &"sneaky_aunt")
	assert_bool(made.ok()).is_true()
	assert_str(made.data["archetype"]).is_equal("sneaky_aunt")
	assert_bool(mentors.has_mentor(&"gran")).is_true()
	assert_int(mentors.mentors["gran"]["presence"]).is_equal(100)
	assert_bool(mentors.is_active(&"gran")).is_true()


func test_the_archetype_is_picked_by_seed_and_prefers_one_not_yet_in_the_party() -> void:
	var seen: Dictionary = {}
	for i in 5:
		var fresh := HllMentors.new(data)
		for n in 5:
			var made := fresh.adopt(StringName("adult_%d" % n), 1, 50, 1, 9 + i)
			seen[made.data["archetype"]] = true
		assert_int(fresh.mentors.size()).is_equal(5)
		var kinds: Dictionary = {}
		for mentor: Dictionary in fresh.mentors.values():
			kinds[mentor["archetype"]] = true
		assert_int(kinds.size()).is_equal(5)
	var again := HllMentors.new(data)
	var a: String = again.adopt(&"x1", 1, 50, 1, 4).data["archetype"]
	var b: String = HllMentors.new(data).adopt(&"x1", 1, 50, 1, 4).data["archetype"]
	assert_str(a).is_equal(b)


func test_bad_mentors_are_refused() -> void:
	assert_int(mentors.adopt(&"Gran", 1, 50, 1, 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.adopt(&"gran", 1, 101, 1, 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.adopt(&"gran", 0, 50, 1, 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.adopt(&"gran", 1, 50, -1, 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.adopt(&"gran", 1, 50, 1, 1, &"pirate").status).is_equal(STATUS.UNKNOWN)
	_adopt()
	var twice := mentors.adopt(&"gran", 1, 50, 1, 1)
	assert_int(twice.status).is_equal(STATUS.DUPLICATE)
	assert_bool(twice.duplicate).is_true()
	assert_int(mentors.mentors.size()).is_equal(1)


func test_a_full_roster_lets_only_a_faded_mentor_go() -> void:
	var cap := int(data.mentors["limits"]["max_mentors"])
	for i in cap:
		assert_bool(mentors.adopt(StringName("m_%d" % i), 1, 50, 1, 3).ok()).is_true()
	assert_int(mentors.adopt(&"extra", 1, 50, 1, 3).status).is_equal(STATUS.LIMIT)
	_fade(8)
	assert_bool(mentors.is_active(&"m_0")).is_false()
	assert_bool(mentors.adopt(&"extra", 1, 50, 1, 3).ok()).is_true()
	assert_int(mentors.mentors.size()).is_equal(cap)


func test_strength_blends_bond_and_presence() -> void:
	_adopt(&"gran", 80)
	assert_float(mentors.strength_of(&"gran")).is_equal_approx(0.88, 0.0001)
	_adopt(&"low", 0)
	assert_float(mentors.strength_of(&"low")).is_equal_approx(0.4, 0.0001)
	assert_float(mentors.strength_of(&"nobody")).is_equal(0.0)


func test_a_mentor_fades_each_season_and_a_close_bond_slows_it() -> void:
	_adopt(&"close", 100)
	_adopt(&"distant", 0)
	mentors.end_season()
	assert_int(mentors.mentors["close"]["presence"]).is_equal(93)
	assert_int(mentors.mentors["distant"]["presence"]).is_equal(86)
	var before := mentors.strength_of(&"distant")
	mentors.end_season()
	assert_float(mentors.strength_of(&"distant")).is_less(before)


func test_a_faded_mentor_stays_on_record_but_cannot_act() -> void:
	_adopt(&"gran", 0, &"grumpy_grandpa")
	var report: Array[Dictionary] = []
	for i in 8:
		report = mentors.end_season()
	assert_int(mentors.mentors["gran"]["presence"]).is_equal(int(data.mentors["fade"]["floor"]))
	assert_bool(mentors.has_mentor(&"gran")).is_true()
	assert_bool(mentors.is_active(&"gran")).is_false()
	assert_bool(report[0]["faded"]).is_false()
	var taught := mentors.teach(&"gran", &"ana", &"sock_judo", "t_f1", 5)
	assert_int(taught.status).is_equal(STATUS.FADED)
	assert_int(mentors.offer_quest(&"gran", "t_f2", 5, 1).status).is_equal(STATUS.FADED)
	assert_int(mentors.assist(&"gran", "battle_1", "t_f3", 5).status).is_equal(STATUS.FADED)
	assert_bool(mentors.can_be_called(&"gran")).is_false()


func test_the_season_that_fades_a_mentor_says_so_once() -> void:
	_adopt(&"gran", 0)
	var faded_seasons := 0
	for i in 10:
		for step in mentors.end_season():
			if step["faded"]:
				faded_seasons += 1
	assert_int(faded_seasons).is_equal(1)


func test_a_mentor_teaches_a_lesson_that_levels_up() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	var taught := mentors.teach(&"gran", &"ana", &"sock_judo", "t_l1", 2)
	assert_bool(taught.ok()).is_true()
	assert_int(taught.data["level"]).is_equal(1)
	assert_str(taught.data["quality"]).is_equal("lesson_sock_judo")
	assert_int(mentors.lesson_level(&"ana", &"sock_judo")).is_equal(1)
	assert_int(mentors.lesson_level(&"bo", &"sock_judo")).is_equal(0)
	assert_int(mentors.mentors["gran"]["bond"]).is_equal(81)


func test_a_lesson_needs_its_cooldown_unless_the_mentor_was_called() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	mentors.teach(&"gran", &"ana", &"sock_judo", "t_c1", 2)
	assert_int(mentors.teach(&"gran", &"ana", &"sock_judo", "t_c2", 3).status).is_equal(
		STATUS.TOO_SOON
	)
	assert_bool(mentors.teach(&"gran", &"ana", &"sock_judo", "t_c3", 3, true).ok()).is_true()
	assert_bool(mentors.teach(&"gran", &"ana", &"sock_judo", "t_c4", 7).ok()).is_true()
	assert_int(mentors.lesson_level(&"ana", &"sock_judo")).is_equal(3)
	var done := mentors.teach(&"gran", &"ana", &"sock_judo", "t_c5", 20)
	assert_int(done.status).is_equal(STATUS.NOTHING_TO_DO)
	assert_int(mentors.lesson_level(&"ana", &"sock_judo")).is_equal(3)


func test_a_lesson_needs_the_right_mentor_and_enough_closeness() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	assert_int(mentors.teach(&"gran", &"ana", &"dog_talk", "t_r1", 2).status).is_equal(
		STATUS.NOT_ALLOWED
	)
	assert_int(mentors.teach(&"gran", &"ana", &"juggling", "t_r2", 2).status).is_equal(
		STATUS.UNKNOWN
	)
	assert_int(mentors.teach(&"gran", &"ANA", &"sock_judo", "t_r3", 2).status).is_equal(
		STATUS.UNKNOWN
	)
	assert_int(mentors.teach(&"nobody", &"ana", &"sock_judo", "t_r4", 2).status).is_equal(
		STATUS.UNKNOWN
	)
	_adopt(&"far", 0, &"drill_nanny")
	_fade(2)
	assert_float(mentors.strength_of(&"far")).is_less(0.4)
	assert_int(mentors.teach(&"far", &"ana", &"diaper_aim", "t_r5", 2).status).is_equal(
		STATUS.LOCKED
	)
	assert_int(mentors.lesson_level(&"ana", &"diaper_aim")).is_equal(0)


func test_only_so_many_pupils_can_learn() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	for i in 16:
		var made := mentors.teach(
			&"gran", StringName("kid_%d" % i), &"sock_judo", "t_p%d" % i, 2, true
		)
		assert_bool(made.ok()).is_true()
	var more := mentors.teach(&"gran", &"kid_extra", &"sock_judo", "t_p_extra", 2, true)
	assert_int(more.status).is_equal(STATUS.LIMIT)


func test_teachable_lists_what_is_ready() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	assert_array(mentors.teachable(&"gran", &"ana", 1)).contains_exactly_in_any_order(
		[&"sock_judo", &"nap_tactics", &"sneak_step"]
	)
	mentors.teach(&"gran", &"ana", &"sock_judo", "t_t1", 1)
	assert_array(mentors.teachable(&"gran", &"ana", 1)).is_empty()
	assert_array(mentors.teachable(&"gran", &"ana", 9)).has_size(3)
	assert_array(mentors.teachable(&"nobody", &"ana", 9)).is_empty()


func test_a_quest_is_built_from_parts_and_reads_well() -> void:
	_adopt()
	var offered := mentors.offer_quest(&"gran", "t_q1", 2, 7)
	assert_bool(offered.ok()).is_true()
	var id := StringName(offered.data["quest"])
	var text := mentors.quest_text(id)
	assert_str(text).is_not_empty()
	assert_bool(text.contains("{")).is_false()
	assert_str(text).contains(str(offered.data["need"]))
	assert_int(offered.data["expires"]).is_equal(2 + int(data.mentors["limits"]["quest_days"]))
	assert_str(mentors.quest_text(&"quest_99")).is_empty()


func test_a_mentor_has_one_quest_at_a_time_and_the_party_holds_only_so_many() -> void:
	_adopt(&"gran")
	_adopt(&"aunt")
	_adopt(&"nanny")
	assert_bool(mentors.offer_quest(&"gran", "t_o1", 2, 7).ok()).is_true()
	assert_int(mentors.offer_quest(&"gran", "t_o2", 2, 7).status).is_equal(STATUS.NOTHING_TO_DO)
	assert_bool(mentors.offer_quest(&"aunt", "t_o3", 2, 7).ok()).is_true()
	assert_int(mentors.offer_quest(&"nanny", "t_o4", 2, 7).status).is_equal(STATUS.LIMIT)
	assert_int(mentors.quests.size()).is_equal(2)


func test_quests_made_over_and_over_do_not_repeat_until_the_pool_is_used() -> void:
	_adopt()
	var goals: int = (data.mentors["quest_goals"] as Dictionary).size()
	var reasons: int = (data.mentors["quest_reasons"] as Array).size()
	var seen: Dictionary = {}
	for day in range(1, 1 + goals * reasons / 2):
		var offered := mentors.offer_quest(&"gran", "t_n%d" % day, day, 3)
		assert_bool(offered.ok()).is_true()
		var quest: Dictionary = mentors.quests[offered.data["quest"]]
		var code := "%s|%d" % [quest["goal"], quest["reason"]]
		assert_bool(seen.has(code)).is_false()
		seen[code] = true
		mentors.quests.clear()


func test_events_move_a_quest_and_finishing_it_pays_bond_and_removes_it() -> void:
	_adopt(&"gran", 50)
	var offered := mentors.offer_quest(&"gran", "t_e1", 2, 7)
	var id: String = offered.data["quest"]
	var goal: String = mentors.quests[id]["goal"]
	var need: int = mentors.quests[id]["need"]
	var last: Array[Dictionary] = []
	for i in need:
		last = mentors.progress(_event_for(goal), 3)
		assert_int(last.size()).is_equal(1)
	assert_bool(last[0]["done"]).is_true()
	assert_int(last[0]["tokens"]).is_between(1, 2)
	assert_bool(mentors.quests.has(id)).is_false()
	assert_int(mentors.mentors["gran"]["bond"]).is_equal(54)


func test_an_event_counts_once_and_unrelated_events_do_nothing() -> void:
	_adopt()
	var offered := mentors.offer_quest(&"gran", "t_u1", 2, 7)
	var id: String = offered.data["quest"]
	var event := _event_for(mentors.quests[id]["goal"])
	assert_int(mentors.progress(event, 3).size()).is_equal(1)
	assert_int(mentors.progress(event, 3).size()).is_equal(0)
	assert_int(mentors.quests.get(id, {"have": 99})["have"]).is_less_equal(1)
	assert_array(mentors.progress({"type": "nap", "event_id": "t_u2"}, 3)).is_empty()
	assert_array(mentors.progress({"type": "chaos_caused"}, 3)).is_empty()
	assert_array(mentors.progress({"type": "chaos_caused", "event_id": "BAD"}, 3)).is_empty()


func test_a_late_quest_fails_and_is_removed() -> void:
	_adopt()
	var offered := mentors.offer_quest(&"gran", "t_x1", 2, 7)
	var id: String = offered.data["quest"]
	assert_array(mentors.end_day(5)).is_empty()
	var expires: int = mentors.quests[id]["expires"]
	var event := _event_for(mentors.quests[id]["goal"])
	assert_array(mentors.progress(event, expires + 1)).is_empty()
	var failed := mentors.end_day(expires + 1)
	assert_int(failed.size()).is_equal(1)
	assert_str(failed[0]["quest"]).is_equal(id)
	assert_dict(mentors.quests).is_empty()


func test_the_first_help_in_a_fight_is_free_and_a_second_needs_a_call() -> void:
	_adopt(&"gran", 80, &"drill_nanny")
	var first := mentors.assist(&"gran", "battle_1", "t_a1", 2)
	assert_bool(first.ok()).is_true()
	assert_str(first.data["help"]).is_equal("damage")
	assert_int(first.data["amount"]).is_equal(4 + int(floorf(8.0 * mentors.strength_of(&"gran"))))
	assert_int(mentors.assist(&"gran", "battle_1", "t_a2", 2).status).is_equal(STATUS.LIMIT)
	assert_bool(mentors.assist(&"gran", "battle_1", "t_a3", 2, true).ok()).is_true()
	assert_int(mentors.assist(&"gran", "battle_1", "t_a4", 2, true).status).is_equal(STATUS.LIMIT)
	assert_bool(mentors.assist(&"gran", "battle_2", "t_a5", 2).ok()).is_true()


func test_help_grows_with_strength_and_is_capped() -> void:
	_adopt(&"strong", 100, &"drill_nanny")
	_adopt(&"weak", 0, &"gossip_granny")
	var big := mentors.assist(&"strong", "b1", "t_s1", 1).data["amount"] as int
	assert_int(big).is_less_equal(12)
	var cap: int = data.mentors["archetypes"]["drill_nanny"]["assist"]["cap"]
	assert_int(big).is_equal(mini(cap, 4 + 8))
	var small := mentors.assist(&"weak", "b1", "t_s2", 1).data["amount"] as int
	assert_int(small).is_less(big)
	_fade(5)
	var after := mentors.assist(&"strong", "b2", "t_s3", 2).data["amount"] as int
	assert_int(after).is_less_equal(big)


func test_bad_fight_input_is_refused() -> void:
	_adopt()
	assert_int(mentors.assist(&"gran", "Bad Battle", "t_b1", 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.assist(&"gran", "b1", "BAD", 1).status).is_equal(STATUS.INVALID)
	assert_int(mentors.assist(&"gran", "b1", "t_b2", -3).status).is_equal(STATUS.INVALID)
	assert_int(mentors.assist(&"nobody", "b1", "t_b3", 1).status).is_equal(STATUS.UNKNOWN)
	var one := mentors.assist(&"gran", "b1", "t_b4", 1)
	assert_bool(one.ok()).is_true()
	assert_int(mentors.assist(&"gran", "b9", "t_b4", 1).status).is_equal(STATUS.DUPLICATE)


func test_a_generation_change_clears_quests_and_lessons_but_keeps_the_mentors() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	mentors.teach(&"gran", &"ana", &"sock_judo", "t_g1", 1)
	mentors.offer_quest(&"gran", "t_g2", 2, 7)
	mentors.assist(&"gran", "b1", "t_g3", 2)
	mentors.next_generation()
	assert_dict(mentors.lessons).is_empty()
	assert_dict(mentors.quests).is_empty()
	assert_bool(mentors.has_mentor(&"gran")).is_true()
	assert_bool(mentors.assist(&"gran", "b1", "t_g4", 5).ok()).is_true()


func test_the_section_saves_validates_and_loads_the_same() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	mentors.teach(&"gran", &"ana", &"sock_judo", "t_v1", 1)
	mentors.offer_quest(&"gran", "t_v2", 2, 7)
	mentors.end_season()
	var saved := mentors.to_dict()
	assert_str(HllMentors.problem_with(saved, data)).is_empty()
	var loaded := HllMentors.from_dict(saved, data)
	assert_dict(loaded.to_dict()).is_equal(saved)
	assert_str(HllMentors.problem_with(HllMentors.empty_dict(), data)).is_empty()
	assert_int(loaded.teach(&"gran", &"ana", &"sock_judo", "t_v1", 9).status).is_equal(
		STATUS.DUPLICATE
	)


func test_a_damaged_section_is_refused_with_a_reason() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	mentors.teach(&"gran", &"ana", &"sock_judo", "t_d1", 1)
	mentors.offer_quest(&"gran", "t_d2", 2, 7)
	var good := mentors.to_dict()
	var quest_id: String = good["quests"].keys()[0]
	var cases: Array[Array] = [
		[["mentors", "gran", "archetype"], "pirate", "not valid"],
		[["mentors", "gran", "actor"], "other", "not valid"],
		[["mentors", "gran", "presence"], 101, "presence"],
		[["lessons", "ana", "sock_judo"], 9, "not valid"],
		[["lessons", "ana", "juggling"], 1, "not valid"],
		[["quests", quest_id, "mentor"], "ghost", "not valid"],
		[["quests", quest_id, "goal"], "nap", "not valid"],
		[["quests", quest_id, "have"], 10, "out of range"],
		[["quests", quest_id, "reason"], 50, "out of range"],
		[["seen_quests"], [-1], "seen_quests"],
	]
	for entry in cases:
		var broken := good.duplicate(true)
		var node: Variant = broken
		var path: Array = entry[0]
		for i in path.size() - 1:
			node = node[path[i]]
		node[path[path.size() - 1]] = entry[1]
		assert_str(HllMentors.problem_with(broken, data)).contains(entry[2])


func test_fuzzed_sections_never_load_unless_valid() -> void:
	_adopt(&"gran", 80, &"grumpy_grandpa")
	mentors.offer_quest(&"gran", "t_z1", 2, 7)
	var rng := HllTestRng.new(63)
	var good := mentors.to_dict()
	for i in 200:
		var broken := good.duplicate(true)
		broken[rng.pick(broken.keys())] = HllFuzz.random_variant(rng, 2)
		if HllMentors.problem_with(broken, data).is_empty():
			var loaded := HllMentors.from_dict(broken, data)
			assert_str(HllMentors.problem_with(loaded.to_dict(), data)).is_empty()


func test_a_seeded_random_history_keeps_every_invariant_and_replays_the_same() -> void:
	var finals: Array[Dictionary] = []
	for run in 2:
		var rng := HllTestRng.new(77)
		var m := HllMentors.new(data)
		for n in 4:
			m.adopt(StringName("adult_%d" % n), 1, rng.int_in(0, 100), 1, 77)
		var actors: Array[StringName] = [&"adult_0", &"adult_1", &"adult_2", &"adult_3"]
		var lessons: Array = data.mentors["lessons"].keys()
		lessons.sort()
		for step in 300:
			var day := 1 + (step >> 2)
			var who: StringName = rng.pick(actors)
			match rng.int_in(0, 5):
				0:
					m.teach(who, &"ana", rng.pick(lessons), "t_r_%d" % step, day, rng.chance(0.3))
				1:
					m.offer_quest(who, "t_r_%d" % step, day, 77, rng.chance(0.3))
				2:
					m.assist(who, "b_%d" % (step >> 3), "t_r_%d" % step, day, rng.chance(0.3))
				3:
					m.end_season()
				4:
					m.end_day(day)
				_:
					m.progress({"type": "story_choice", "event_id": "t_r_%d" % step}, day)
			assert_int(m.quests.size()).is_less_equal(2)
			for mentor: Dictionary in m.mentors.values():
				assert_int(mentor["presence"]).is_between(5, 100)
				assert_int(mentor["bond"]).is_between(0, 100)
			assert_str(HllMentors.problem_with(m.to_dict(), data)).is_empty()
		finals.append(m.to_dict())
	assert_dict(finals[0]).is_equal(finals[1])
