# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## What is particular to each fight sequence kind.


func _party(players: int) -> Array:
	var party: Array = []
	for _i in players:
		party.append({})
	return party


# ---------------------------------------------------------------- rhythm


func test_rhythm_scores_like_the_legacy_chart_run() -> void:
	var sequence := HllSequenceBot.make(&"rhythm", 12, 0.5, 1) as HllRhythmSequence
	var run := HllChartRun.new(sequence.chart(), 0.5, HllRhythmSequence.LEAD_IN_BEATS)
	var offsets: Array[float] = [0.0, 0.03, 0.07, 0.12, 0.16, -0.02]
	var chart := sequence.chart()
	for i in chart.size():
		var t := (
			(HllRhythmSequence.LEAD_IN_BEATS + float(chart[i]["beat"])) * 0.5
			+ offsets[i % offsets.size()]
		)
		t = snappedf(t, 0.001)
		var lane := int(chart[i]["lane"])
		run.press(lane, t)
		sequence.input({"t": t, "a": "lane", "v": float(lane), "p": 0})
	assert_float(float(sequence.finish()["score"])).is_equal_approx(
		float(run.result()["accuracy"]), 0.0001
	)


func test_rhythm_gives_the_legacy_hit_log_the_net_battle_checks() -> void:
	var sequence := HllSequenceBot.make(&"rhythm", 13, 0.4, 1) as HllRhythmSequence
	HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
	var log := sequence.hit_log()
	assert_int(log.size()).is_equal(sequence.chart().size())
	assert_str(HllNetBattle.check_hits(sequence.chart(), log, sequence.duration_sec)).is_empty()
	assert_float(HllSession.accuracy_of(log)).is_equal_approx(
		float(sequence.finish()["score"]), 0.0001
	)


func test_rhythm_takes_an_authored_chart_as_its_seed() -> void:
	var sequence := HllRhythmSequence.new()
	assert_str(sequence.set_chart([{"beat": 0.0, "lane": 1}, {"beat": 1.0, "lane": 3}])).is_empty()
	assert_str(sequence.setup(1, 0.5, _party(1))).is_empty()
	assert_int(sequence.chart().size()).is_equal(2)
	assert_str(sequence.set_chart([{"beat": 0.0}])).is_not_empty()
	assert_str(sequence.set_chart([{"beat": 0.0, "lane": 4}])).is_not_empty()
	assert_str(sequence.set_chart([{"beat": -1.0, "lane": 1}])).is_not_empty()
	assert_str(sequence.set_chart(["x"])).is_not_empty()
	var big: Array = []
	for i in HllRhythmSequence.MAX_CHART_NOTES + 1:
		big.append({"beat": float(i) * 0.1, "lane": 0})
	assert_str(sequence.set_chart(big)).is_not_empty()


func test_rhythm_ignores_a_note_that_is_not_yours() -> void:
	var sequence := HllSequenceBot.make(&"rhythm", 14, 0.5, 2) as HllRhythmSequence
	var chart := sequence.chart()
	var t := (HllRhythmSequence.LEAD_IN_BEATS + float(chart[0]["beat"])) * 0.5
	# Note 0 belongs to slot 0; slot 1 pressing it earns nothing.
	var stray := sequence.input({"t": t, "a": "lane", "v": float(chart[0]["lane"]), "p": 1})
	assert_bool(bool(stray["accepted"])).is_true()
	assert_int(int(stray["grade"])).is_equal(-1)
	var own := sequence.input({"t": t, "a": "lane", "v": float(chart[0]["lane"]), "p": 0})
	assert_int(int(own["grade"])).is_equal(HllRhythmJudge.Grade.PERFECT)
	(
		assert_bool(bool(sequence.input({"t": t + 1.0, "a": "lane", "v": 7.0, "p": 0})["accepted"]))
		. is_false()
	)


# ---------------------------------------------------------------- mash


func test_mash_a_team_that_pulls_wins_and_a_team_that_idles_loses() -> void:
	for players in [1, 3, 6]:
		var idle := HllSequenceBot.make(&"mash", 5, 0.5, players)
		var strong := HllSequenceBot.make(&"mash", 5, 0.5, players)
		HllSequenceBot.play(strong, HllSequenceBot.perfect_log(strong))
		assert_float(float(idle.finish()["score"])).is_less(0.12)
		assert_float(float(strong.finish()["score"])).is_greater(0.8)


func test_mash_batches_are_bounded_by_what_a_hand_can_press() -> void:
	var sequence := HllSequenceBot.make(&"mash", 6, 0.5, 1)
	(
		assert_bool(bool(sequence.input({"t": 0.4, "a": "pull", "v": 99.0, "p": 0})["accepted"]))
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": 0.4, "a": "pull", "v": 0.0, "p": 0})["accepted"]))
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": 0.4, "a": "pull", "v": 1.5, "p": 0})["accepted"]))
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": 0.4, "a": "pull", "v": 5.0, "p": 0})["accepted"]))
		. is_true()
	)
	# Too soon after the last batch.
	(
		assert_bool(bool(sequence.input({"t": 0.5, "a": "pull", "v": 1.0, "p": 0})["accepted"]))
		. is_false()
	)
	assert_int(HllMashSequence.batch_limit(0.35)).is_equal(5)
	assert_int(HllMashSequence.batch_limit(100.0)).is_equal(HllMashSequence.MAX_BATCH)


func test_mash_pull_batches_come_from_polling_and_presses() -> void:
	var sequence := HllSequenceBot.make(&"mash", 6, 0.5, 2) as HllMashSequence
	for _i in 4:
		sequence.control_event(HllSequenceInput.Pad.ACTION, true, 0.1, 0)
	sequence.control_event(HllSequenceInput.Pad.ACTION, false, 0.1, 0)
	assert_int(sequence.poll(0.1, 0).size()).is_equal(0)
	var batch := sequence.poll(0.4, 0)
	assert_int(batch.size()).is_equal(1)
	assert_float(float(batch[0]["v"])).is_equal(4.0)
	assert_bool(bool(sequence.input(batch[0])["accepted"])).is_true()
	assert_int(sequence.poll(5.0, 0).size()).is_equal(0)
	assert_int(sequence.poll(5.0, 9).size()).is_equal(0)


func test_mash_rope_depends_on_the_log_and_not_on_when_it_is_drawn() -> void:
	var a := HllSequenceBot.make(&"mash", 8, 0.5, 1) as HllMashSequence
	var b := HllSequenceBot.make(&"mash", 8, 0.5, 1) as HllMashSequence
	for sequence in [a, b]:
		sequence.input({"t": 1.0, "a": "pull", "v": 5.0, "p": 0})
	for t in 100:
		a.visual(float(t) * 0.07)
	assert_float(float(a.finish()["score"])).is_equal(float(b.finish()["score"]))


func test_mash_the_enemy_pulls_harder_against_a_bigger_team() -> void:
	var solo := HllSequenceBot.make(&"mash", 5, 0.5, 1) as HllMashSequence
	var team := HllSequenceBot.make(&"mash", 5, 0.5, 4) as HllMashSequence
	assert_float(team.rope_at(0.0)).is_equal(0.0)
	assert_float(team.rope_at(3.0)).is_less(solo.rope_at(3.0))


# ---------------------------------------------------------------- throw


func test_throw_hits_the_ghosts_and_spares_the_cats() -> void:
	var found := false
	for seed_value in 60:
		var sequence := HllSequenceBot.make(&"throw", seed_value, 0.8, 1) as HllThrowSequence
		var targets := sequence.targets()
		var decoy := -1
		for i in targets.size():
			if bool(targets[i]["decoy"]):
				decoy = i
		if decoy < 0:
			continue
		found = true
		var t := (float(targets[decoy]["t0"]) + float(targets[decoy]["t1"])) * 0.5
		var x := sequence.target_x(decoy, t)
		if absf(x - 0.5) > t:
			continue
		var verdict := sequence.input({"t": t, "a": "throw", "v": x, "p": 0})
		assert_bool(bool(verdict["decoy"])).is_true()
		assert_float(float(sequence.finish()["score"])).is_equal(0.0)
		break
	assert_bool(found).is_true()


func test_throw_refuses_an_aim_that_moved_too_fast_and_empty_ammo() -> void:
	var sequence := HllSequenceBot.make(&"throw", 3, 0.5, 1) as HllThrowSequence
	(
		assert_bool(bool(sequence.input({"t": 0.1, "a": "throw", "v": 1.0, "p": 0})["accepted"]))
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": 0.1, "a": "throw", "v": 1.5, "p": 0})["accepted"]))
		. is_false()
	)
	var ammo := sequence.ammo_left()
	var t := 0.0
	var taken := 0
	for _i in ammo + 5:
		t += 0.1
		if bool(sequence.input({"t": t, "a": "throw", "v": 0.5, "p": 0})["accepted"]):
			taken += 1
	assert_int(taken).is_equal(ammo)
	assert_int(sequence.ammo_left()).is_equal(0)


func test_throw_aim_moves_with_held_controls() -> void:
	var sequence := HllSequenceBot.make(&"throw", 4, 0.5, 1) as HllThrowSequence
	sequence.control_event(HllSequenceInput.Pad.RIGHT, true, 0.0, 0)
	sequence.advance(0.2)
	var sent := sequence.control_event(HllSequenceInput.Pad.ACTION, true, 0.2, 0)
	assert_float(float(sent["v"])).is_equal_approx(0.7, 0.002)
	assert_bool(bool(sequence.input(sent)["accepted"])).is_true()
	sequence.control_event(HllSequenceInput.Pad.RIGHT, false, 0.3, 0)
	sequence.advance(5.0)
	var held := sequence.control_event(HllSequenceInput.Pad.ACTION, true, 5.0, 0)
	assert_float(float(held["v"])).is_equal_approx(0.8, 0.002)
	assert_bool(sequence.projectile_for(0).is_empty()).is_false()


# ---------------------------------------------------------------- dodge


func test_dodge_every_pattern_can_be_survived_with_every_wave_dodged() -> void:
	for seed_value in 150:
		for difficulty in [0.0, 0.5, 1.0]:
			var sequence := (
				HllSequenceBot.make(&"dodge", seed_value, difficulty, 1) as HllDodgeSequence
			)
			var times: Array[float] = []
			for hazard in sequence.hazards():
				if not bool(hazard["fake"]) and not times.has(float(hazard["t"])):
					times.append(float(hazard["t"]))
			times.sort()
			assert_int(HllSequenceBot.safe_path(sequence, times).size()).is_equal(times.size())


func test_dodge_the_bot_dodges_everything_and_standing_still_does_not() -> void:
	var standing := 0
	for seed_value in 30:
		var sequence := HllSequenceBot.make(&"dodge", seed_value, 0.7, 2) as HllDodgeSequence
		HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
		assert_float(float(sequence.finish()["score"])).is_equal(1.0)
		var idle := HllSequenceBot.make(&"dodge", seed_value, 0.7, 2)
		if float(idle.finish()["score"]) < 1.0:
			standing += 1
	assert_int(standing).is_greater(15)


func test_dodge_steps_one_lane_at_a_time() -> void:
	var sequence := HllSequenceBot.make(&"dodge", 2, 0.2, 1) as HllDodgeSequence
	var here := sequence.lane_of_slot(0, INF)
	(
		assert_bool(
			bool(sequence.input({"t": 0.5, "a": "move", "v": float(here + 2), "p": 0})["accepted"])
		)
		. is_false()
	)
	(
		assert_bool(
			bool(sequence.input({"t": 0.5, "a": "move", "v": float(here), "p": 0})["accepted"])
		)
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": 0.5, "a": "move", "v": -1.0, "p": 0})["accepted"]))
		. is_false()
	)
	(
		assert_bool(
			bool(sequence.input({"t": 0.5, "a": "move", "v": float(here + 1), "p": 0})["accepted"])
		)
		. is_true()
	)
	(
		assert_bool(
			bool(sequence.input({"t": 0.55, "a": "move", "v": float(here), "p": 0})["accepted"])
		)
		. is_false()
	)
	assert_int(sequence.lane_of_slot(0, 0.4)).is_equal(here)
	assert_int(sequence.lane_of_slot(0, 0.6)).is_equal(here + 1)


func test_dodge_controls_step_but_not_off_the_edge() -> void:
	var sequence := HllSequenceBot.make(&"dodge", 2, 0.2, 1) as HllDodgeSequence
	var left := sequence.control_event(HllSequenceInput.Pad.LEFT, true, 0.5, 0)
	assert_float(float(left["v"])).is_equal(float(sequence.lane_of_slot(0, 0.0) - 1))
	sequence.input(left)
	(
		assert_bool(sequence.control_event(HllSequenceInput.Pad.LEFT, true, 1.0, 0).is_empty())
		. is_true()
	)
	assert_bool(sequence.control_event(HllSequenceInput.Pad.UP, true, 1.0, 0).is_empty()).is_true()
	(
		assert_bool(sequence.control_event(HllSequenceInput.Pad.RIGHT, false, 1.0, 0).is_empty())
		. is_true()
	)


func test_dodge_a_team_is_scored_on_every_player() -> void:
	var sequence := HllSequenceBot.make(&"dodge", 9, 0.7, 2) as HllDodgeSequence
	var both := HllSequenceBot.perfect_log(sequence)
	var only_first: Array[Dictionary] = []
	for event in both:
		if int(event["p"]) == 0:
			only_first.append(event)
	HllSequenceBot.play(sequence, only_first)
	var score := float(sequence.finish()["score"])
	var idle_second := HllSequenceBot.make(&"dodge", 9, 0.7, 2)
	assert_float(score).is_less_equal(1.0)
	assert_float(score).is_greater_equal(float(idle_second.finish()["score"]))


# ---------------------------------------------------------------- needle


func test_needle_only_the_owner_stops_a_round_once_and_only_in_its_window() -> void:
	var sequence := HllSequenceBot.make(&"needle", 7, 0.5, 2) as HllNeedleSequence
	var start := HllNeedleSequence.FIRST_SEC
	assert_int(sequence.round_at(0.0)).is_equal(-1)
	assert_int(sequence.round_at(start + 0.1)).is_equal(0)
	assert_int(sequence.round_at(start + HllNeedleSequence.WINDOW_SEC + 0.1)).is_equal(-1)
	assert_bool(bool(sequence.input({"t": 0.1, "a": "stop", "p": 0})["accepted"])).is_false()
	(
		assert_bool(bool(sequence.input({"t": start + 0.5, "a": "stop", "p": 1})["accepted"]))
		. is_false()
	)
	assert_bool(bool(sequence.input({"t": start + 0.5, "a": "stop", "p": 0})["accepted"])).is_true()
	(
		assert_bool(bool(sequence.input({"t": start + 0.9, "a": "stop", "p": 0})["accepted"]))
		. is_false()
	)
	assert_int(sequence.owner_of(0)).is_equal(0)
	assert_int(sequence.owner_of(1)).is_equal(1)


func test_needle_closer_to_the_spot_scores_higher() -> void:
	var sequence := HllSequenceBot.make(&"needle", 15, 0.3, 1) as HllNeedleSequence
	var scores: Array[float] = []
	for r in sequence.round_count():
		var start := (
			HllNeedleSequence.FIRST_SEC
			+ float(r) * (HllNeedleSequence.WINDOW_SEC + HllNeedleSequence.GAP_SEC)
		)
		var center := float(sequence.spot(r)["center"])
		var best := 2.0
		var worst := -1.0
		var best_t := start
		var worst_t := start
		var t := start
		while t < start + HllNeedleSequence.WINDOW_SEC:
			var d := absf(sequence.needle_at(r, snappedf(t, 0.001)) - center)
			if d < best:
				best = d
				best_t = t
			if d > worst:
				worst = d
				worst_t = t
			t += 0.01
		var near := HllSequenceBot.make(&"needle", 15, 0.3, 1) as HllNeedleSequence
		var far := HllSequenceBot.make(&"needle", 15, 0.3, 1) as HllNeedleSequence
		near.input({"t": best_t, "a": "stop", "p": 0})
		far.input({"t": worst_t, "a": "stop", "p": 0})
		scores.append(float(near.finish()["score"]) - float(far.finish()["score"]))
	for gain in scores:
		assert_float(gain).is_greater_equal(0.0)


func test_needle_every_motion_stays_on_the_bar() -> void:
	for seed_value in 40:
		var sequence := HllSequenceBot.make(&"needle", seed_value, 0.9, 3) as HllNeedleSequence
		for r in sequence.round_count():
			var start := (
				HllNeedleSequence.FIRST_SEC
				+ float(r) * (HllNeedleSequence.WINDOW_SEC + HllNeedleSequence.GAP_SEC)
			)
			for k in 50:
				assert_float(sequence.needle_at(r, start + float(k) * 0.05)).is_between(
					-0.0001, 1.0001
				)
	(
		assert_int((HllSequenceBot.make(&"needle", 1, 0.0, 5) as HllNeedleSequence).round_count())
		. is_greater_equal(5)
	)


# ---------------------------------------------------------------- simon


func test_simon_rounds_grow_and_a_wrong_symbol_costs() -> void:
	var sequence := HllSequenceBot.make(&"simon", 3, 0.5, 1) as HllSimonSequence
	var first := sequence.round_window(0)
	var last := sequence.round_window(sequence.round_count() - 1)
	assert_int(int(last["length"])).is_greater(int(first["length"]))
	var symbols := sequence.symbols()
	var t := float(first["input_start"]) + 0.2
	(
		assert_bool(bool(sequence.input({"t": t - 1.0, "a": "sym", "v": 0.0, "p": 0})["accepted"]))
		. is_false()
	)
	var wrong := (symbols[0] + 1) % 4
	(
		assert_bool(
			bool(sequence.input({"t": t, "a": "sym", "v": float(wrong), "p": 0})["correct"])
		)
		. is_false()
	)
	var right := sequence.input({"t": t + 0.3, "a": "sym", "v": float(symbols[1]), "p": 0})
	assert_bool(bool(right["correct"])).is_true()
	(
		assert_bool(bool(sequence.input({"t": t + 0.6, "a": "sym", "v": 9.0, "p": 0})["accepted"]))
		. is_false()
	)
	assert_int(int(sequence.state_at(t + 0.7)["index"])).is_equal(2)


func test_simon_a_team_answers_in_turn() -> void:
	var sequence := HllSequenceBot.make(&"simon", 3, 0.5, 3) as HllSimonSequence
	var window := sequence.round_window(0)
	var t := float(window["input_start"]) + 0.2
	var symbol := float(sequence.symbols()[0])
	(
		assert_bool(bool(sequence.input({"t": t, "a": "sym", "v": symbol, "p": 1})["accepted"]))
		. is_false()
	)
	(
		assert_bool(bool(sequence.input({"t": t, "a": "sym", "v": symbol, "p": 0})["accepted"]))
		. is_true()
	)
	assert_int(sequence.owner_of(4)).is_equal(1)


func test_simon_shows_before_it_asks() -> void:
	var sequence := HllSequenceBot.make(&"simon", 3, 0.5, 1) as HllSimonSequence
	assert_str(String(sequence.state_at(1.0)["phase"])).is_equal("show")
	assert_str(sequence.prompt_key(1.0)).is_equal("sequence.simon.show")
	var window := sequence.round_window(0)
	assert_str(String(sequence.state_at(float(window["input_start"]) + 0.1)["phase"])).is_equal(
		"input"
	)
	assert_str(String(sequence.state_at(float(window["end"]) + 0.1)["phase"])).is_equal("gap")


# ---------------------------------------------------------------- chord


func test_chord_the_buttons_must_land_together() -> void:
	var tight := HllSequenceBot.make(&"chord", 4, 0.5, 2) as HllChordSequence
	var loose := HllSequenceBot.make(&"chord", 4, 0.5, 2) as HllChordSequence
	for chord in tight.chords():
		for pair: Array in chord["pairs"]:
			tight.input(
				{"t": float(chord["t"]), "a": "btn", "v": float(pair[1]), "p": int(pair[0])}
			)
		var late := 0.0
		for pair: Array in chord["pairs"]:
			loose.input(
				{"t": float(chord["t"]) + late, "a": "btn", "v": float(pair[1]), "p": int(pair[0])}
			)
			late += tight.window_sec * 0.9
	assert_float(float(tight.finish()["score"])).is_equal(1.0)
	assert_float(float(loose.finish()["score"])).is_less(float(tight.finish()["score"]))


func test_chord_mashing_costs_points() -> void:
	var sequence := HllSequenceBot.make(&"chord", 4, 0.5, 1) as HllChordSequence
	var t := 0.0
	for i in 60:
		t += 0.1
		sequence.input({"t": t, "a": "btn", "v": float(i % 4), "p": 0})
	var mashed := float(sequence.finish()["score"])
	var careful := HllSequenceBot.make(&"chord", 4, 0.5, 1)
	HllSequenceBot.play(careful, HllSequenceBot.perfect_log(careful))
	assert_float(mashed).is_less(float(careful.finish()["score"]) - 0.3)


func test_chord_solo_needs_several_buttons_and_a_team_one_each() -> void:
	var solo := HllSequenceBot.make(&"chord", 4, 0.2, 1) as HllChordSequence
	for chord in solo.chords():
		assert_int((chord["pairs"] as Array).size()).is_greater_equal(2)
	var team := HllSequenceBot.make(&"chord", 4, 0.2, 3) as HllChordSequence
	for chord in team.chords():
		var slots: Array = []
		for pair: Array in chord["pairs"]:
			slots.append(pair[0])
		assert_array(slots).contains_exactly([0, 1, 2])
	assert_bool(bool(solo.input({"t": 1.0, "a": "btn", "v": 4.0, "p": 0})["accepted"])).is_false()


# ---------------------------------------------------------------- crawl


func test_crawl_same_knee_twice_is_a_stumble() -> void:
	var sequence := HllSequenceBot.make(&"crawl", 6, 0.5, 1) as HllCrawlSequence
	assert_bool(bool(sequence.input({"t": 0.2, "a": "left", "p": 0})["moved"])).is_true()
	assert_bool(bool(sequence.input({"t": 0.4, "a": "left", "p": 0})["stumble"])).is_true()
	# Locked out for a moment, then crawling again.
	assert_bool(bool(sequence.input({"t": 0.55, "a": "right", "p": 0})["locked"])).is_true()
	assert_bool(bool(sequence.input({"t": 0.9, "a": "right", "p": 0})["moved"])).is_true()
	assert_int(sequence.steps_of(0)).is_equal(2)
	assert_int(sequence.stumbles()).is_equal(1)


func test_crawl_beats_the_rival_with_a_steady_rhythm_and_loses_when_idle() -> void:
	for players in [1, 4, 6]:
		var sequence := HllSequenceBot.make(&"crawl", 6, 1.0, players) as HllCrawlSequence
		HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
		assert_float(float(sequence.finish()["score"])).is_greater(0.7)
		assert_float(sequence.rival_total()).is_greater(5.0)
		assert_float(sequence.rival_at(sequence.duration_sec)).is_equal_approx(
			sequence.rival_total(), 0.0001
		)


func test_crawl_the_action_control_alternates_knees() -> void:
	var sequence := HllSequenceBot.make(&"crawl", 6, 0.5, 1) as HllCrawlSequence
	var one := sequence.control_event(HllSequenceInput.Pad.ACTION, true, 0.2, 0)
	assert_str(String(one["a"])).is_equal("left")
	sequence.input(one)
	var two := sequence.control_event(HllSequenceInput.Pad.ACTION, true, 0.4, 0)
	assert_str(String(two["a"])).is_equal("right")
	(
		assert_bool(sequence.control_event(HllSequenceInput.Pad.ACTION, false, 0.4, 0).is_empty())
		. is_true()
	)
