# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The boss on top of the engine: starting, the telegraphed intent, phases, the
## cooperative weak point, scaling, adaptation, barks and what the fight leaves behind.

const SOCK: StringName = &"mismatched_sock_monster"
const SMART := HllBossSim.Persona.SMART
const MASH := HllBossSim.Persona.MASH
const SLEEPY := HllBossSim.Persona.SLEEPY


func _fight(
	boss_id: StringName = SOCK, size: int = 2, seed_value: int = 1, memory: HllBossMemory = null
) -> HllBossBattle:
	return HllBossFixture.start(HllBossFixture.shipped(boss_id), size, seed_value, memory)


func _logged(battle: HllBossBattle, type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in battle.log:
		if entry["type"] == type:
			out.append(entry)
	return out


func _said(battle: HllBossBattle, trigger: StringName) -> bool:
	for entry in _logged(battle, &"bark"):
		if entry["ref"] == trigger:
			return true
	return false


func _play_out(battle: HllBossBattle, persona: HllBossSim.Persona) -> void:
	var steps := 0
	while not battle.is_finished() and steps < HllBossSim.MAX_STEPS:
		steps += 1
		HllBossSim.step(battle, persona)


# --- starting ---------------------------------------------------------------------


func test_a_fight_starts_with_a_telegraphed_intent_and_a_sequence() -> void:
	var battle := _fight()
	assert_str(String(battle.error)).is_empty()
	assert_int(battle.engine.round_number).is_equal(1)
	assert_str(battle.plan.label).is_not_empty()
	assert_str(battle.engine.intent.label).is_equal(battle.plan.label)
	assert_str(String(battle.plan.sequence_id)).is_not_empty()
	assert_int(battle.plan.round_number).is_equal(1)
	assert_bool(_logged(battle, &"bark").is_empty()).is_false()
	assert_array(HllBossSim.check_boss(battle, 0)).is_empty()


func test_start_refuses_a_missing_or_incomplete_setup() -> void:
	assert_str(String(HllBossBattle.start(null).error)).is_equal("bad_setup")
	var setup := HllBossSim.setup_for(1, HllBossFixture.shipped(SOCK), 2, HllBossMemory.new())
	setup.memory = null
	assert_str(String(HllBossBattle.start(setup).error)).is_equal("bad_setup")
	var no_boss := HllBossSim.setup_for(1, HllBossFixture.shipped(SOCK), 2, HllBossMemory.new())
	no_boss.def = null
	assert_str(String(HllBossBattle.start(no_boss).error)).is_equal("bad_setup")


func test_a_locked_boss_does_not_start() -> void:
	var def := HllBossFixture.shipped(&"vacuum_wraith")
	var memory := HllBossMemory.new()
	var setup := HllBossBattle.Setup.create(1, HllBossSim.party(2), def, memory)
	assert_str(String(HllBossBattle.start(setup).error)).is_equal("locked")
	setup.unlocks.grant(def.unlock_id, &"test")
	assert_str(String(HllBossBattle.start(setup).error)).is_empty()


func test_a_boss_with_problems_does_not_start() -> void:
	var def := HllBossFixture.simple_def()
	def.phases = []
	var battle := HllBossFixture.start(def)
	assert_str(String(battle.error)).is_equal("bad_boss")
	assert_object(battle.engine).is_null()
	assert_bool(battle.tick(1000)).is_false()


func test_the_engine_refuses_a_party_of_none_or_seven() -> void:
	for size in [0, 7]:
		var def := HllBossFixture.shipped(SOCK)
		var setup := HllBossBattle.Setup.create(1, HllBossSim.party(size), def, HllBossMemory.new())
		assert_str(String(HllBossBattle.start(setup).error)).is_equal("party_size")


func test_every_shipped_boss_starts_at_every_party_size() -> void:
	for id in HllBossData.boss_ids():
		for size in range(1, 7):
			var battle := _fight(id, size)
			assert_str(String(battle.error)).is_empty()
			assert_int(battle.engine.party_size).is_equal(size)


# --- the intent -------------------------------------------------------------------


func test_the_engine_acts_on_the_intent_the_boss_announced() -> void:
	for id in HllBossData.boss_ids():
		var battle := _fight(id, 3, 5)
		var checked := 0
		while not battle.is_finished() and checked < 12:
			checked += 1
			var announced := battle.plan
			var round_no := battle.engine.round_number
			HllBossSim.step(battle, SMART)
			var types: Array[StringName] = []
			for event in battle.engine.event_log:
				if int(event["round"]) == round_no and event["actor"] == battle.boss_id():
					types.append(event["type"])
			if not battle.engine.fighter(battle.boss_id()).alive():
				continue
			if announced.surge:
				assert_bool(types.has(&"surge") or types.has(&"enemy_staggered")).is_true()
			else:
				assert_bool(types.has(&"move_used")).is_true()
		assert_int(checked).is_greater(0)


func test_an_attack_label_names_the_baby_it_is_aimed_at() -> void:
	for seed_value in 20:
		var battle := _fight(SOCK, 3, seed_value)
		if battle.plan.surge:
			continue
		var target := battle.engine.fighter(battle.plan.target_id)
		assert_str(battle.plan.label).contains(target.display_name)
		assert_bool(target.alive()).is_true()


func _until_surge(battle: HllBossBattle) -> bool:
	var steps := 0
	while not battle.plan.surge and not battle.is_finished() and steps < 8:
		steps += 1
		HllBossSim.step(battle, SLEEPY)
	return battle.plan.surge


func test_a_surge_plan_is_a_whole_party_hit_a_combo_can_stagger() -> void:
	var battle := _fight(&"lullaby_banshee", 2, 3)
	assert_bool(_until_surge(battle)).is_true()
	assert_int(battle.engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)
	assert_int(battle.enemy.surge_power).is_greater(0)
	assert_str(battle.enemy.surge_name).is_not_empty()
	assert_str(battle.engine.intent.label).is_equal(battle.plan.label)


func test_a_combo_staggers_a_boss_surge() -> void:
	var battle := _fight(&"lullaby_banshee", 2, 3)
	assert_bool(_until_surge(battle)).is_true()
	var round_no := battle.engine.round_number
	HllBossSim.step(battle, SMART)
	var staggered := false
	for event in battle.engine.event_log:
		if int(event["round"]) == round_no and event["type"] == &"enemy_staggered":
			staggered = true
	assert_bool(staggered).is_true()


func test_an_unstaggered_surge_hits_every_standing_baby() -> void:
	var battle := _fight(&"lullaby_banshee", 3, 3)
	assert_bool(_until_surge(battle)).is_true()
	var round_no := battle.engine.round_number
	HllBossSim.step(battle, SLEEPY)
	var hit: Dictionary = {}
	for event in battle.engine.event_log:
		if (
			int(event["round"]) == round_no
			and event["type"] == &"damage"
			and event["ref"] == &"surge"
		):
			hit[event["target"]] = true
	assert_int(hit.size()).is_equal(3)


func test_the_same_seed_gives_the_same_fight() -> void:
	for id in HllBossData.boss_ids():
		var first := HllBossSim.run(11, HllBossFixture.shipped(id), 3, SMART)
		var second := HllBossSim.run(11, HllBossFixture.shipped(id), 3, SMART)
		assert_int(second.digest).is_equal(first.digest)
		assert_int(second.rounds).is_equal(first.rounds)


func test_different_seeds_give_different_fights() -> void:
	var digests: Dictionary = {}
	for seed_value in 30:
		var report := HllBossSim.run(seed_value, HllBossFixture.shipped(SOCK), 3, MASH)
		digests[report.digest] = true
	assert_int(digests.size()).is_greater(20)


# --- phases and the weak point ----------------------------------------------------


func test_a_smart_party_takes_every_boss_through_its_phases() -> void:
	for id in HllBossData.boss_ids():
		var report := HllBossSim.run(3, HllBossFixture.shipped(id), 4, SMART)
		assert_array(report.problems).is_empty()
		assert_str(String(report.outcome)).is_equal("won")
		assert_int(report.phases_seen).is_greater_equal(2)


func test_phases_enter_when_hp_falls_below_their_threshold() -> void:
	var battle := _fight(SOCK, 2, 4)
	var def := battle.def
	var seen: Array[int] = []
	while not battle.is_finished():
		var share := float(battle.boss().hp) / float(battle.boss().max_hp)
		assert_int(battle.phase_index).is_less(def.phases.size())
		if battle.phase_index + 1 < def.phases.size():
			assert_float(share).is_greater_equal(def.phases[battle.phase_index + 1].enter_below)
		if seen.is_empty() or seen[seen.size() - 1] != battle.phase_index:
			seen.append(battle.phase_index)
		HllBossSim.step(battle, SMART)
	for i in seen.size():
		assert_int(seen[i]).is_equal(i)
	assert_int(seen.size()).is_greater_equal(2)


func test_a_phase_change_swaps_the_guard_weakness_and_moves() -> void:
	var battle := _fight(&"vacuum_wraith", 2, 4)
	var first_moves := battle.enemy.moves.duplicate()
	var first_guard := battle.enemy.guard_mult
	while not battle.is_finished() and battle.phase_index == 0:
		HllBossSim.step(battle, SMART)
	if battle.is_finished():
		return
	assert_array(battle.enemy.moves).is_not_equal(first_moves)
	assert_float(battle.enemy.guard_mult).is_not_equal(first_guard)
	assert_str(String(_logged(battle, &"phase")[1]["ref"])).is_equal(
		String(battle.def.phases[1].id)
	)


func test_a_team_combo_opens_the_weak_point_for_two_or_more_babies() -> void:
	var battle := _fight(SOCK, 2, 4)
	assert_bool(battle.is_exposed()).is_false()
	HllBossSim.step(battle, SMART)
	assert_int(battle.exposures).is_equal(1)
	assert_bool(battle.is_exposed()).is_true()
	assert_bool(battle.boss().statuses.has(&"exposed")).is_true()
	assert_int(_logged(battle, &"exposed").size()).is_equal(1)


func test_spamming_one_move_never_opens_the_weak_point_while_two_babies_stand() -> void:
	for size in range(2, 7):
		var battle := _fight(SOCK, size, 2)
		var steps := 0
		while not battle.is_finished() and steps < 20:
			steps += 1
			var before := battle.living_party().size()
			var opened := battle.exposures
			HllBossSim.step(battle, MASH)
			if before >= 2 and battle.living_party().size() >= 2:
				assert_int(battle.exposures).is_equal(opened)


func test_a_lone_baby_opens_the_weak_point_by_hitting_what_the_boss_fears() -> void:
	var battle := _fight(SOCK, 1, 2)
	HllBossSim.step(battle, SMART)
	assert_int(battle.exposures).is_equal(1)
	var spam := _fight(SOCK, 1, 2)
	spam.engine.submit(
		&"baby_0",
		1,
		&"nap_shield",
		&"baby_0",
		1.0,
		1.0,
		false,
		HllBattleFixture.at(spam.engine, &"nap_shield")
	)
	spam.tick(spam.engine.round_deadline_msec)
	assert_int(spam.exposures).is_equal(0)


func test_when_only_one_baby_still_stands_the_lone_rule_applies() -> void:
	var battle := _fight(SOCK, 2, 4)
	battle.engine.fighter(&"baby_1").hp = 0
	battle.engine.fighter(&"baby_1").downed = true
	var weak := battle.boss().weakness
	var when := HllBattleFixture.at(battle.engine, weak)
	battle.engine.submit(&"baby_0", 1, weak, battle.boss_id(), 1.0, 1.0, false, when)
	battle.tick(when)
	assert_int(battle.exposures).is_equal(1)


func test_an_exposed_boss_takes_more_damage_for_a_round() -> void:
	var plain := _fight(&"dust_bunny_queen", 2, 6)
	var open := _fight(&"dust_bunny_queen", 2, 6)
	open.add_status(open.boss_id(), &"exposed")
	for battle in [plain, open]:
		var when := HllBattleFixture.at(battle.engine, &"binky_blast")
		battle.engine.submit(&"baby_0", 1, &"binky_blast", battle.boss_id(), 1.0, 1.0, false, when)
		battle.tick(battle.engine.round_deadline_msec)
	var lost_plain := plain.boss().max_hp - plain.boss().hp
	var lost_open := open.boss().max_hp - open.boss().hp
	assert_int(lost_open).is_greater(lost_plain)


func test_a_weak_point_that_opens_lasts_a_limited_time() -> void:
	var battle := _fight(SOCK, 2, 4)
	HllBossSim.step(battle, SMART)
	assert_bool(battle.is_exposed()).is_true()
	HllBossSim.step(battle, SLEEPY)
	HllBossSim.step(battle, SLEEPY)
	assert_bool(battle.is_exposed()).is_false()


# --- scaling ----------------------------------------------------------------------


func test_boss_hp_grows_with_the_party_and_starts_gentler_for_one_or_two() -> void:
	var def := HllBossFixture.shipped(SOCK)
	var hps: Array[int] = []
	for size in range(1, 7):
		hps.append(_fight(SOCK, size).boss().max_hp)
	for i in range(1, hps.size()):
		assert_int(hps[i]).is_greater(hps[i - 1])
	assert_int(hps[0]).is_equal(
		HllBattleEngine.scaled_enemy_hp(roundi(def.base_hp * HllBossScaling.SOLO_HP_SHARE), 1)
	)
	assert_int(hps[5]).is_equal(HllBattleEngine.scaled_enemy_hp(def.base_hp, 6))


func test_surge_power_falls_a_little_for_each_extra_baby_and_has_a_floor() -> void:
	var previous := 1000
	for size in range(1, 7):
		var power := HllBossScaling.surge_power(100, size)
		assert_int(power).is_less_equal(previous)
		previous = power
	assert_int(HllBossScaling.surge_power(100, 1)).is_equal(100)
	assert_int(HllBossScaling.surge_power(100, 6)).is_equal(75)
	assert_int(HllBossScaling.surge_power(100, 60)).is_equal(70)
	assert_int(HllBossScaling.surge_power(1, 6)).is_greater_equal(1)


func test_counts_scale_with_the_party() -> void:
	assert_int(HllBossScaling.count(4, 1, 0.5)).is_equal(4)
	assert_int(HllBossScaling.count(4, 3, 0.5)).is_equal(5)
	assert_int(HllBossScaling.count(4, 6, 0.5)).is_equal(6)
	assert_int(HllBossScaling.count(4, 0, 0.5)).is_equal(4)


func test_a_party_of_every_size_can_win_every_boss_and_a_sleeping_one_cannot() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossFixture.shipped(id)
		for size in range(1, 7):
			var report := HllBossSim.run(7, def, size, SMART)
			assert_array(report.problems).is_empty()
			assert_str(String(report.outcome)).is_equal("won")
		var napping := HllBossSim.run(7, def, 3, SLEEPY)
		assert_array(napping.problems).is_empty()
		assert_str(String(napping.outcome)).is_equal("lost")


# --- adapting to the party --------------------------------------------------------


func test_the_first_fight_does_not_adapt() -> void:
	var battle := _fight(SOCK, 2, 1, HllBossMemory.new())
	assert_int(battle.adapt_level).is_equal(0)
	assert_str(String(battle.favourite)).is_empty()
	assert_str(String(battle.boss().weakness)).is_equal("spit_up_splash")


func test_adaptation_grows_with_fights_up_to_a_limit() -> void:
	assert_int(HllBossScaling.adapt_level(HllBossFixture.memory_with_fights(0))).is_equal(0)
	assert_int(HllBossScaling.adapt_level(HllBossFixture.memory_with_fights(1))).is_equal(0)
	assert_int(HllBossScaling.adapt_level(HllBossFixture.memory_with_fights(2))).is_equal(1)
	assert_int(HllBossScaling.adapt_level(HllBossFixture.memory_with_fights(5))).is_equal(2)
	assert_int(HllBossScaling.adapt_level(HllBossFixture.memory_with_fights(40))).is_equal(3)


func test_a_boss_that_studied_the_party_stops_fearing_its_favourite_move() -> void:
	var memory := HllBossFixture.memory_with_fights(4)
	memory.record_move_use(&"spit_up_splash", 30)
	memory.record_move_use(&"binky_blast", 12)
	memory.record_move_use(&"diaper_bomb", 2)
	var battle := _fight(SOCK, 2, 1, memory)
	assert_str(String(battle.favourite)).is_equal("spit_up_splash")
	assert_str(String(battle.boss().weakness)).is_not_equal("spit_up_splash")
	assert_str(String(battle.boss().weakness)).is_equal("teething_chomp")
	assert_bool(_said(battle, &"adapt")).is_true()


func test_a_boss_keeps_its_weakness_when_the_favourite_is_not_it() -> void:
	var memory := HllBossFixture.memory_with_fights(4)
	memory.record_move_use(&"binky_blast", 30)
	var battle := _fight(SOCK, 2, 1, memory)
	assert_str(String(battle.boss().weakness)).is_equal("spit_up_splash")


func test_a_boss_gets_tougher_as_it_studies_the_party() -> void:
	var base_hp := HllBossFixture.shipped(SOCK).base_hp
	var base := _fight(SOCK, 2, 1, HllBossMemory.new()).boss().max_hp
	var studied := _fight(SOCK, 2, 1, HllBossFixture.memory_with_fights(40)).boss().max_hp
	assert_int(studied).is_equal(
		HllBattleEngine.scaled_enemy_hp(
			HllBossScaling.adapt_hp(roundi(base_hp * HllBossScaling.DUO_HP_SHARE), 3), 2
		)
	)
	assert_int(studied).is_greater(base)


func test_a_studied_boss_reaches_more_often_for_the_move_that_answers_the_favourite() -> void:
	var memory := HllBossFixture.memory_with_fights(40)
	memory.record_move_use(&"spit_up_splash", 40)
	var counter := 0
	var baseline := 0
	for seed_value in 200:
		var studied := _fight(SOCK, 2, seed_value, HllBossMemory.from_dict(memory.to_dict()))
		var fresh := _fight(SOCK, 2, seed_value, HllBossMemory.new())
		counter += 1 if studied.plan.choice.counters.has(&"spit_up_splash") else 0
		baseline += 1 if fresh.plan.choice.counters.has(&"spit_up_splash") else 0
	assert_int(counter).is_greater(baseline)


func test_the_party_leaning_on_a_move_is_remembered_and_changes_the_next_fight() -> void:
	var memory := HllBossMemory.new()
	var first := _fight(SOCK, 2, 1, memory)
	_play_out(first, MASH)
	assert_int(int(memory.move_use["diaper_bomb"])).is_greater(3)
	assert_array(memory.favourite_moves(1)).is_equal([&"diaper_bomb"])
	memory.record_fight(&"vacuum_wraith", true, 5)
	memory.record_fight(&"vacuum_wraith", true, 5)
	var second := _fight(SOCK, 2, 2, memory)
	assert_str(String(second.favourite)).is_equal("diaper_bomb")
	assert_int(second.adapt_level).is_greater(0)


# --- what the fight leaves behind -------------------------------------------------


func test_a_finished_fight_records_itself_once() -> void:
	var memory := HllBossMemory.new()
	var battle := _fight(SOCK, 3, 2, memory)
	assert_dict(battle.report()).is_empty()
	_play_out(battle, SMART)
	assert_bool(battle.is_finished()).is_true()
	assert_int(memory.fights_against(SOCK)).is_equal(1)
	assert_bool(memory.defeated(SOCK)).is_true()
	assert_bool(battle.tick(10000000)).is_false()
	assert_bool(battle.tick(10000000)).is_false()
	assert_int(memory.fights_against(SOCK)).is_equal(1)
	var report := battle.report()
	assert_str(String(report["outcome"])).is_equal("won")
	assert_str(String(report["boss"])).is_equal("mismatched_sock_monster")
	assert_int(int(report["rounds"])).is_equal(battle.engine.round_number)
	assert_int(int(report["digest"])).is_equal(battle.digest())


func test_beating_a_boss_unlocks_what_it_guards() -> void:
	var memory := HllBossMemory.new()
	var battle := _fight(SOCK, 3, 2, memory)
	_play_out(battle, SMART)
	assert_bool(HllBossUnlocks.local(memory).is_unlocked(&"beat_mismatched_sock_monster")).is_true()
	var lost := _fight(&"dust_bunny_queen", 3, 2, memory)
	_play_out(lost, SLEEPY)
	assert_str(String(lost.engine.outcome)).is_equal("lost")
	assert_bool(HllBossUnlocks.local(memory).is_unlocked(&"beat_dust_bunny_queen")).is_false()
	assert_int(int((memory.fights["dust_bunny_queen"] as Dictionary)["lost"])).is_equal(1)


func test_every_party_move_in_the_fight_is_counted_in_the_memory() -> void:
	var memory := HllBossMemory.new()
	var battle := _fight(SOCK, 2, 3, memory)
	_play_out(battle, SMART)
	var total := 0
	for key: Variant in memory.move_use:
		total += int(memory.move_use[key])
	var used := 0
	for key: Variant in battle.fight_move_use:
		used += int(battle.fight_move_use[key])
	assert_int(total).is_equal(used)
	assert_int(total).is_greater(4)


func test_the_saved_section_stays_valid_after_a_fight() -> void:
	var memory := HllBossMemory.new()
	for id in [SOCK, &"dust_bunny_queen"]:
		_play_out(_fight(id, 4, 9, memory), SMART)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()


# --- barks ------------------------------------------------------------------------


func test_the_boss_speaks_when_the_weak_point_opens_and_when_it_falls() -> void:
	var battle := _fight(SOCK, 2, 4)
	_play_out(battle, SMART)
	for entry in _logged(battle, &"bark"):
		assert_str(String(entry["text"])).is_not_empty()
	assert_bool(_said(battle, &"open")).is_true()
	assert_bool(_said(battle, &"exposed")).is_true()
	assert_bool(_said(battle, &"defeat")).is_true()


func test_a_party_wipe_gets_the_victory_bark() -> void:
	var battle := _fight(SOCK, 2, 4)
	_play_out(battle, SLEEPY)
	var last := _logged(battle, &"bark").back() as Dictionary
	assert_str(String(last["ref"])).is_equal("victory")


func test_barks_do_not_repeat_until_every_line_has_been_said() -> void:
	var memory := HllBossMemory.new()
	var said: Array[String] = []
	for seed_value in 3:
		var battle := _fight(SOCK, 2, seed_value, memory)
		for entry in _logged(battle, &"bark"):
			if entry["ref"] == &"open":
				said.append(String(entry["text"]))
	assert_int(said.size()).is_equal(3)
	var unique: Dictionary = {}
	for text in said:
		unique[text] = true
	assert_int(unique.size()).is_equal(3)


func test_bark_text_comes_from_the_catalogue() -> void:
	var battle := _fight(SOCK, 2, 4)
	var entry := _logged(battle, &"bark")[0]
	var key := "boss.mismatched_sock_monster.bark_open_%d" % int(entry["amount"])
	assert_str(String(entry["text"])).is_equal(HllContent.locale().text(key))


func test_an_external_novelty_source_drives_the_bark_choice() -> void:
	var memory := HllBossMemory.new()
	var fake := FakeNovelty.new()
	fake.scores["boss_bark|mismatched_sock_monster:open:2"] = 1.0
	var setup := HllBossSim.setup_for(1, HllBossFixture.shipped(SOCK), 2, memory)
	setup.novelty = HllBossNovelty.with_source(memory, fake)
	var battle := HllBossBattle.start(setup)
	var entry := _logged(battle, &"bark")[0]
	assert_int(int(entry["amount"])).is_equal(2)
	assert_bool(fake.marks.has("boss_bark|mismatched_sock_monster:open:2")).is_true()


class FakeNovelty:
	extends RefCounted
	var marks: Array[String] = []
	var scores: Dictionary = {}

	func score(kind: StringName, key: StringName) -> float:
		return float(scores.get("%s|%s" % [kind, key], 0.1))

	func mark(kind: StringName, key: StringName) -> void:
		marks.append("%s|%s" % [kind, key])


# --- sequences --------------------------------------------------------------------


func test_the_boss_asks_for_the_sequences_of_its_phase() -> void:
	var memory := HllBossMemory.new()
	var known: Array[StringName] = [&"simon", &"mash", &"crawl", &"rhythm"]
	var setup := HllBossSim.setup_for(1, HllBossFixture.shipped(SOCK), 2, memory)
	setup.sequences = HllBossSequences.create(memory, setup.novelty, known)
	var battle := HllBossBattle.start(setup)
	var asked: Dictionary = {}
	while not battle.is_finished():
		var phase := battle.current_phase()
		assert_bool(phase.sequence_ids.has(battle.plan.sequence_id)).is_true()
		asked[battle.plan.sequence_id] = true
		HllBossSim.step(battle, SMART)
	assert_int(asked.size()).is_greater(1)


func test_without_the_framework_every_round_asks_for_the_rhythm() -> void:
	var memory := HllBossMemory.new()
	var setup := HllBossSim.setup_for(1, HllBossFixture.shipped(SOCK), 2, memory)
	setup.sequences = HllBossSequences.create(memory, setup.novelty)
	var battle := HllBossBattle.start(setup)
	_play_out(battle, SMART)
	for entry in battle.report()["sequences"]:
		assert_str(String(entry)).is_equal("rhythm")


# --- refused requests and recovery ------------------------------------------------


func test_a_refused_action_changes_nothing_and_the_next_valid_one_works() -> void:
	var battle := _fight(SOCK, 2, 4)
	var before := battle.digest()
	var late := battle.engine.submit(
		&"baby_0", 1, &"binky_blast", battle.boss_id(), 1.0, 1.0, false, 99999999
	)
	assert_bool(late.accepted).is_false()
	var bad := battle.engine.submit(
		&"nobody", 1, &"binky_blast", battle.boss_id(), 1.0, 1.0, false, 5000
	)
	assert_bool(bad.accepted).is_false()
	assert_int(battle.digest()).is_equal(before)
	assert_bool(battle.tick(0)).is_false()
	HllBossSim.step(battle, SMART)
	assert_int(battle.engine.round_number).is_equal(2)


func test_a_baby_that_leaves_does_not_stall_the_boss_plan() -> void:
	var battle := _fight(SOCK, 3, 4)
	battle.engine.mark_away(&"baby_2")
	HllBossSim.step(battle, SMART)
	assert_int(battle.engine.round_number).is_equal(2)
	assert_str(battle.plan.label).is_not_empty()
	assert_array(HllBossSim.check_boss(battle, 0)).is_empty()


func test_the_snapshot_describes_the_boss_for_a_screen() -> void:
	var battle := _fight(SOCK, 2, 4)
	var snapshot := battle.snapshot()
	var boss: Dictionary = snapshot["boss"]
	assert_str(String(boss["id"])).is_equal("mismatched_sock_monster")
	assert_int(int(boss["phases"])).is_equal(3)
	assert_bool(bool(boss["cooperative"])).is_true()
	assert_array(boss["weak_combos"]).contains([&"wet_chomp"])
	assert_bool((boss["plan"] as Dictionary).has("label")).is_true()
	assert_bool(snapshot.has("fighters")).is_true()
