# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## Damage, statuses, team combos, the guard/surge enemy, downed and recovery,
## and the three ways a battle ends.

const F := preload("res://tests/battle/battle_fixture.gd")


func _damage_to(engine: HllBattleEngine, target: StringName, ref: StringName = &"") -> int:
	for event in F.events(engine, &"damage"):
		if event["target"] == target and (ref == &"" or event["ref"] == ref):
			return int(event["amount"])
	return -1


## Plays one solo round: the first baby acts, everyone else idles to the deadline.
func _solo_round(
	engine: HllBattleEngine, move_id: StringName, accuracy: float = 1.0, crit: bool = false
) -> void:
	F.act(engine, &"baby_0", move_id, &"", accuracy, 1.0, crit)
	F.expire(engine)


# --- Damage and rhythm accuracy ----------------------------------------------


func test_guarded_enemy_takes_reduced_damage() -> void:
	var engine := F.engine(5, 2)
	_solo_round(engine, &"binky_blast")
	assert_int(_damage_to(engine, &"sock_monster")).is_equal(9)
	assert_bool(F.has_event(engine, &"guarded")).is_true()


func test_accuracy_scales_damage_within_bounds() -> void:
	var low := F.engine(5, 2)
	_solo_round(low, &"binky_blast", 0.0)
	assert_int(_damage_to(low, &"sock_monster")).is_equal(3)
	var high := F.engine(5, 2)
	_solo_round(high, &"binky_blast", 1.0)
	assert_int(_damage_to(high, &"sock_monster")).is_equal(9)


func test_crit_and_weakness_multiply() -> void:
	var crit := F.engine(5, 2)
	_solo_round(crit, &"binky_blast", 1.0, true)
	assert_int(_damage_to(crit, &"sock_monster")).is_equal(14)
	assert_bool(F.has_event(crit, &"crit")).is_true()
	var weak := F.engine(5, 2)
	_solo_round(weak, &"spit_up_splash")
	assert_int(_damage_to(weak, &"sock_monster", &"spit_up_splash")).is_equal(16)
	assert_bool(F.has_event(weak, &"weakness")).is_true()


func test_defense_accuracy_cuts_enemy_damage() -> void:
	var foe := F.plain_enemy([HllBattleData.move(&"sock_slam")])
	var wait := F.make_move(&"m_wait", HllMove.Kind.BUFF, 0, HllMove.Target.SELF)
	var best := F.custom([wait], {}, 1, foe)
	F.act(best, &"baby_0", &"m_wait", &"", 0.0, 1.0)
	best.tick(1000)
	var worst := F.custom([wait], {}, 1, foe)
	F.act(worst, &"baby_0", &"m_wait", &"", 0.0, 0.0)
	worst.tick(1000)
	assert_int(_damage_to(best, &"baby_0")).is_equal(3)
	assert_int(_damage_to(worst, &"baby_0")).is_equal(21)


# --- Statuses ----------------------------------------------------------------


func _status_engine(statuses: Array[HllStatus], moves: Array[HllMove]) -> HllBattleEngine:
	var table := {}
	for def in statuses:
		table[def.id] = def
	moves.append(F.make_move(&"m_wait", HllMove.Kind.BUFF, 0, HllMove.Target.SELF))
	return F.custom(moves, table, 1)


func _apply_each_round(engine: HllBattleEngine, move_id: StringName, rounds: int) -> void:
	for _r in rounds:
		assert_bool(F.play(engine, &"baby_0", move_id)).is_true()


func test_refresh_keeps_the_longer_duration() -> void:
	var engine := _status_engine(
		[F.make_status(&"s_a", 3)],
		[F.make_move(&"m_a", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_a", 1.0)]
	)
	_apply_each_round(engine, &"m_a", 1)
	assert_int(engine.fighter(&"test_foe").statuses[&"s_a"]).is_equal(3)
	F.act(engine, &"baby_0", &"m_a")
	engine.tick(engine.round_started_msec + 5000)
	assert_int(engine.fighter(&"test_foe").statuses[&"s_a"]).is_equal(3)
	assert_bool(F.has_event(engine, &"status_refreshed", &"s_a")).is_true()


func test_extend_adds_turns_up_to_the_cap() -> void:
	var def := F.make_status(&"s_e", 3, HllStatus.Stacking.EXTEND)
	def.max_turns = 5
	var engine := _status_engine(
		[def], [F.make_move(&"m_e", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_e", 1.0)]
	)
	_apply_each_round(engine, &"m_e", 2)
	assert_int(engine.fighter(&"test_foe").statuses[&"s_e"]).is_equal(5)
	_apply_each_round(engine, &"m_e", 1)
	assert_int(engine.fighter(&"test_foe").statuses[&"s_e"]).is_equal(5)


func test_ignore_leaves_a_running_status_alone() -> void:
	var engine := _status_engine(
		[F.make_status(&"s_i", 3, HllStatus.Stacking.IGNORE)],
		[F.make_move(&"m_i", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_i", 1.0)]
	)
	_apply_each_round(engine, &"m_i", 2)
	assert_int(engine.fighter(&"test_foe").statuses[&"s_i"]).is_equal(2)
	assert_bool(F.has_event(engine, &"status_resisted", &"s_i")).is_true()


func test_damage_over_time_ticks_then_expires() -> void:
	var burn := F.make_status(&"s_burn", 2)
	burn.per_turn_damage = 5
	var engine := _status_engine(
		[burn],
		[F.make_move(&"m_burn", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_burn", 1.0)]
	)
	_apply_each_round(engine, &"m_burn", 1)
	_apply_each_round(engine, &"m_wait", 2)
	assert_int(F.events(engine, &"tick_damage").size()).is_equal(2)
	assert_int(F.events(engine, &"status_expired").size()).is_equal(1)
	assert_dict(engine.fighter(&"test_foe").statuses).is_empty()
	assert_int(engine.fighter(&"test_foe").hp).is_equal(490)


func test_a_new_status_cancels_its_opposite() -> void:
	var calm := F.make_status(&"s_calm", 3)
	calm.cancels = [&"s_jitter"]
	var engine := _status_engine(
		[F.make_status(&"s_jitter", 3), calm],
		[
			F.make_move(
				&"m_jitter", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_jitter", 1.0
			),
			F.make_move(&"m_calm", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_calm", 1.0),
		]
	)
	_apply_each_round(engine, &"m_jitter", 1)
	_apply_each_round(engine, &"m_calm", 1)
	var held: Dictionary = engine.fighter(&"test_foe").statuses
	assert_bool(held.has(&"s_jitter")).is_false()
	assert_bool(held.has(&"s_calm")).is_true()
	assert_bool(F.has_event(engine, &"status_removed", &"s_jitter")).is_true()


func test_status_on_a_missed_chart_does_not_land() -> void:
	var engine := _status_engine(
		[F.make_status(&"s_a", 3)],
		[F.make_move(&"m_a", HllMove.Kind.DEBUFF, 0, HllMove.Target.ENEMY, &"s_a", 1.0)]
	)
	F.act(engine, &"baby_0", &"m_a", &"", 0.1)
	engine.tick(1000)
	assert_dict(engine.fighter(&"test_foe").statuses).is_empty()


func test_healing_cleanses_harmful_statuses_only() -> void:
	var engine := F.engine(3, 2)
	var patient := engine.fighter(&"baby_0")
	patient.statuses[&"sticky"] = 2
	patient.statuses[&"hyped"] = 2
	F.act(engine, &"baby_0", &"cuddle_heal", &"baby_0")
	F.expire(engine)
	assert_bool(F.has_event(engine, &"status_removed", &"sticky")).is_true()
	assert_bool(F.has_event(engine, &"status_removed", &"hyped")).is_false()


func test_heal_cannot_exceed_max_hp() -> void:
	var engine := F.engine(3, 2)
	engine.fighter(&"baby_1").hp = 880
	F.act(engine, &"baby_0", &"cuddle_heal", &"baby_1")
	F.expire(engine)
	assert_int(F.events(engine, &"heal")[0]["amount"]).is_equal(20)
	assert_array(engine.check_invariants()).is_empty()


# --- Team combos and the cooperative objective -------------------------------


func _combo_round(
	engine: HllBattleEngine, first: StringName, second: StringName, accuracy: float = 1.0
) -> void:
	F.act(engine, &"baby_0", first, &"", accuracy)
	F.act(engine, &"baby_1", second, &"", accuracy)
	assert_bool(engine.tick(engine.round_started_msec + 6000)).is_true()


func test_combo_fires_with_clear_cause_and_effect() -> void:
	var engine := F.engine(5, 2)
	_combo_round(engine, &"tantrum_wail", &"diaper_bomb")
	var combo := F.events(engine, &"combo")
	assert_int(combo.size()).is_equal(1)
	assert_str(String(combo[0]["ref"])).is_equal("wail_and_bomb")
	assert_int(_damage_to(engine, &"sock_monster", &"wail_and_bomb")).is_equal(18)
	assert_bool(F.has_event(engine, &"guard_broken", &"wail_and_bomb")).is_true()
	assert_bool(engine.fighter(&"sock_monster").statuses.has(&"spooked")).is_true()


func test_combo_works_in_either_order() -> void:
	var engine := F.engine(5, 2)
	F.act(engine, &"baby_0", &"diaper_bomb")
	F.act(engine, &"baby_1", &"tantrum_wail")
	engine.tick(engine.round_started_msec + 6000)
	assert_int(F.events(engine, &"combo").size()).is_equal(1)


func test_combo_needs_two_different_babies_and_decent_accuracy() -> void:
	var weak := F.engine(5, 2)
	_combo_round(weak, &"tantrum_wail", &"diaper_bomb", 0.3)
	assert_array(F.events(weak, &"combo")).is_empty()
	var half := F.engine(5, 2)
	F.act(half, &"baby_0", &"tantrum_wail", &"", 1.0)
	F.act(half, &"baby_1", &"diaper_bomb", &"", 0.39)
	half.tick(half.round_started_msec + 6000)
	assert_array(F.events(half, &"combo")).is_empty()
	var wrong_pair := F.engine(5, 2)
	_combo_round(wrong_pair, &"tantrum_wail", &"binky_blast")
	assert_array(F.events(wrong_pair, &"combo")).is_empty()
	var solo := F.engine(5, 1)
	F.act(solo, &"baby_0", &"tantrum_wail")
	solo.tick(solo.round_started_msec + 6000)
	assert_array(F.events(solo, &"combo")).is_empty()


func test_one_combo_fires_once_per_round() -> void:
	var engine := F.engine(5, 4)
	F.act(engine, &"baby_0", &"tantrum_wail")
	F.act(engine, &"baby_1", &"tantrum_wail")
	F.act(engine, &"baby_2", &"diaper_bomb")
	F.act(engine, &"baby_3", &"diaper_bomb")
	assert_bool(engine.tick(engine.round_started_msec + 6000)).is_true()
	assert_int(F.events(engine, &"combo").size()).is_equal(1)


func test_support_combo_heals_both_participants() -> void:
	var engine := F.engine(5, 2)
	engine.fighter(&"baby_0").hp = 800
	engine.fighter(&"baby_1").hp = 800
	F.act(engine, &"baby_0", &"nap_shield")
	F.act(engine, &"baby_1", &"cuddle_heal", &"baby_1")
	engine.tick(engine.round_started_msec + 6000)
	var combo_heals := 0
	for event in F.events(engine, &"heal"):
		if event["ref"] == &"snuggle_pile":
			assert_int(event["amount"]).is_equal(8)
			combo_heals += 1
	assert_int(combo_heals).is_equal(2)
	assert_bool(engine.is_guarded()).is_true()


func test_guard_opens_for_two_rounds_then_returns() -> void:
	var engine := F.engine(5, 2)
	_combo_round(engine, &"tantrum_wail", &"diaper_bomb")
	assert_bool(engine.is_guarded()).is_false()
	assert_int(engine.guard_open_rounds()).is_equal(1)
	_solo_round(engine, &"binky_blast")
	# 18 power x1.5 x1.4 spooked, no guard.
	assert_int(F.events(engine, &"damage", 2)[0]["amount"]).is_equal(38)
	assert_bool(F.events(engine, &"guarded", 2).is_empty()).is_true()
	assert_bool(F.has_event(engine, &"guard_restored")).is_true()
	assert_bool(engine.is_guarded()).is_true()


func test_surge_is_telegraphed_and_hits_everyone() -> void:
	var engine := F.engine(5, 2)
	F.expire(engine)
	F.expire(engine)
	assert_int(engine.round_number).is_equal(3)
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)
	assert_str(engine.intent.label).contains("Static Surge")
	F.expire(engine)
	var hits := F.events(engine, &"damage", 3)
	assert_int(hits.size()).is_equal(2)
	for hit in hits:
		assert_str(String(hit["ref"])).is_equal("surge")
		assert_int(hit["amount"]).is_equal(21)


func test_team_combo_staggers_the_surge() -> void:
	var engine := F.engine(5, 2)
	F.expire(engine)
	F.expire(engine)
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)
	_combo_round(engine, &"tantrum_wail", &"diaper_bomb")
	assert_bool(F.has_event(engine, &"surge_staggered")).is_true()
	assert_bool(F.has_event(engine, &"enemy_staggered")).is_true()
	assert_bool(F.has_event(engine, &"surge")).is_false()
	assert_bool(F.has_event(engine, &"damage", &"surge")).is_false()


func test_intent_is_published_before_the_enemy_acts() -> void:
	var engine := F.engine(9, 1)
	for r in 2:
		var planned := engine.intent
		assert_str(planned.label).contains("Baby 0")
		var expected_move := planned.move_id
		var expected_target := planned.target_id
		F.expire(engine)
		var used := F.events(engine, &"move_used", r + 1)[0]
		assert_str(String(used["ref"])).is_equal(String(expected_move))
		assert_str(String(used["target"])).is_equal(String(expected_target))
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)


func test_enemy_without_guard_or_surge_behaves_plainly() -> void:
	var engine := F.engine(2, 2, &"haunted_mobile")
	assert_bool(engine.is_guarded()).is_false()
	for _r in 8:
		assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.ATTACK)
		F.expire(engine)
	assert_array(engine.check_invariants()).is_empty()


# --- Downed and recovery -----------------------------------------------------


func test_status_damage_downs_and_clears_statuses() -> void:
	var engine := F.engine(3, 2)
	var baby := engine.fighter(&"baby_0")
	baby.hp = 2
	baby.statuses[&"sticky"] = 3
	F.expire(engine)
	assert_bool(baby.downed).is_true()
	assert_int(baby.hp).is_equal(0)
	assert_dict(baby.statuses).is_empty()
	assert_bool(F.has_event(engine, &"downed", &"sticky")).is_true()
	assert_str(String(engine.outcome)).is_equal("")
	assert_str(String(F.act(engine, &"baby_0", &"binky_blast").reason)).is_equal("downed")


func test_downed_baby_action_is_dropped_when_felled_before_acting() -> void:
	var engine := F.engine(3, 2)
	var baby := engine.fighter(&"baby_0")
	F.act(engine, &"baby_0", &"binky_blast")
	baby.hp = 2
	baby.statuses[&"sticky"] = 3
	F.expire(engine)
	assert_bool(F.has_event(engine, &"dropped", &"binky_blast")).is_true()
	assert_bool(F.has_event(engine, &"move_used", &"binky_blast")).is_false()


func test_teammate_heal_revives_a_downed_baby() -> void:
	var engine := F.engine(3, 2)
	var baby := engine.fighter(&"baby_0")
	baby.hp = 0
	baby.downed = true
	F.act(engine, &"baby_1", &"cuddle_heal", &"baby_0", 0.0)
	F.expire(engine)
	var revived := F.events(engine, &"revived")
	assert_int(revived.size()).is_equal(1)
	assert_int(revived[0]["amount"]).is_equal(225)
	assert_bool(baby.downed).is_false()
	assert_bool(F.act(engine, &"baby_0", &"binky_blast").accepted).is_true()


func test_downed_baby_calms_down_once() -> void:
	var engine := F.engine(3, 2)
	var baby := engine.fighter(&"baby_0")
	baby.hp = 0
	baby.downed = true
	F.expire(engine)
	F.expire(engine)
	assert_bool(baby.downed).is_true()
	F.expire(engine)
	assert_bool(baby.downed).is_false()
	assert_int(baby.hp).is_equal(180)
	assert_bool(F.has_event(engine, &"calmed")).is_true()
	baby.hp = 0
	baby.downed = true
	for _r in 4:
		F.expire(engine)
	assert_bool(baby.downed).is_true()
	assert_int(F.events(engine, &"calmed").size()).is_equal(1)


func test_downed_tantrum_draws_a_stronger_enemy_hit() -> void:
	var foe := F.plain_enemy([HllBattleData.move(&"sock_slam")])
	var wait := F.make_move(&"m_wait", HllMove.Kind.BUFF, 0, HllMove.Target.SELF)
	var calm := F.custom([wait], {}, 2, foe)
	F.expire(calm)
	var loud := F.custom([wait], {}, 2, foe)
	loud.fighter(&"baby_0").hp = 0
	loud.fighter(&"baby_0").downed = true
	F.expire(loud)
	assert_int(F.events(calm, &"damage")[0]["amount"]).is_equal(16)
	assert_int(_damage_to(loud, &"baby_1")).is_equal(17)


# --- Endings -----------------------------------------------------------------


func test_total_defeat_records_the_outcome_once() -> void:
	var engine := F.engine(3, 1)
	engine.fighter(&"baby_0").hp = 1
	var guard := 0
	while engine.phase == HllBattleEngine.Phase.PLANNING and guard < 20:
		F.expire(engine)
		guard += 1
	assert_str(String(engine.outcome)).is_equal("lost")
	assert_int(F.events(engine, &"battle_end").size()).is_equal(1)
	assert_array(engine.check_invariants()).is_empty()
	var state := engine.take_outcome_state()
	assert_bool(state[&"night_lost"]).is_true()
	assert_bool(state[&"night_won"]).is_false()
	assert_dict(engine.take_outcome_state()).is_empty()
	var result := engine.result()
	assert_array(result["downed"]).is_equal([&"baby_0"])
	assert_array(result["survivors"]).is_empty()
	assert_bool(engine.tick(999999)).is_false()
	assert_array(HllBattleSim.check_log(engine.event_log)).is_empty()


func test_victory_stops_the_round_immediately() -> void:
	var engine := F.engine(3, 2)
	engine.fighter(&"sock_monster").hp = 1
	F.act(engine, &"baby_0", &"binky_blast")
	F.act(engine, &"baby_1", &"binky_blast")
	assert_bool(engine.tick(engine.round_started_msec + 6000)).is_true()
	assert_str(String(engine.outcome)).is_equal("won")
	assert_int(F.events(engine, &"move_used").size()).is_equal(1)
	assert_bool(F.has_event(engine, &"dropped")).is_false()
	var state := engine.take_outcome_state()
	assert_bool(state[&"night_won"]).is_true()
	assert_array(HllBattleSim.check_log(engine.event_log)).is_empty()


func test_status_damage_can_win_the_battle() -> void:
	var engine := F.engine(3, 2)
	var boss := engine.fighter(&"sock_monster")
	boss.hp = 3
	boss.statuses[&"sticky"] = 2
	F.expire(engine)
	assert_str(String(engine.outcome)).is_equal("won")
	assert_int(F.events(engine, &"move_used").size()).is_equal(0)


func test_stalemate_ends_as_a_defeat() -> void:
	var wait := F.make_move(&"m_wait", HllMove.Kind.BUFF, 0, HllMove.Target.SELF)
	var engine := F.custom([wait], {}, 1)
	var guard := 0
	while engine.phase == HllBattleEngine.Phase.PLANNING and guard < 100:
		F.expire(engine)
		guard += 1
	assert_str(String(engine.outcome)).is_equal("lost")
	assert_int(engine.round_number).is_equal(HllBattleEngine.MAX_ROUNDS + 1)
	assert_bool(F.has_event(engine, &"battle_end", &"exhausted")).is_true()


func test_outcome_state_is_empty_while_the_battle_runs() -> void:
	var engine := F.engine(3, 2)
	assert_dict(engine.take_outcome_state()).is_empty()
	assert_array(engine.check_invariants()).is_empty()
	var snap := engine.snapshot()
	assert_bool(snap["guarded"]).is_true()
	assert_int(snap["round"]).is_equal(1)
