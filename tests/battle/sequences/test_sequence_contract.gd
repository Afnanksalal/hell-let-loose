extends GdUnitTestSuite
## What every fight sequence kind promises, checked on all of them: setup rules, a pattern
## that depends only on the seed, bounded scores, refused input, and a log the host can
## replay to the same score.

const KINDS: Array[StringName] = [
	&"rhythm", &"mash", &"throw", &"dodge", &"needle", &"simon", &"chord", &"crawl"
]


func _party(players: int) -> Array:
	var party: Array = []
	for _i in players:
		party.append({})
	return party


func test_every_built_in_kind_is_registered() -> void:
	for kind in KINDS:
		assert_bool(HllSequenceRegistry.has(kind)).is_true()
		var sequence := HllSequenceRegistry.create(kind)
		assert_object(sequence).is_not_null()
		assert_str(String(sequence.id)).is_equal(String(kind))
		assert_bool(sequence.actions().is_empty()).is_false()


func test_setup_refuses_bad_difficulty_and_bad_parties() -> void:
	for kind in KINDS:
		var sequence := HllSequenceRegistry.create(kind)
		assert_str(sequence.setup(1, NAN, _party(1))).is_not_empty()
		assert_str(sequence.setup(1, INF, _party(1))).is_not_empty()
		assert_str(sequence.setup(1, -0.1, _party(1))).is_not_empty()
		assert_str(sequence.setup(1, 1.1, _party(1))).is_not_empty()
		assert_str(sequence.setup(1, 0.5, [])).is_not_empty()
		assert_str(sequence.setup(1, 0.5, _party(7))).is_not_empty()
		assert_str(sequence.setup(1, 0.5, [1])).is_not_empty()
		assert_bool(sequence.is_set_up()).is_false()
		# A refusal leaves the sequence usable.
		assert_str(sequence.setup(1, 0.5, _party(1))).is_empty()
		assert_bool(sequence.is_set_up()).is_true()


func test_the_pattern_depends_only_on_the_seed() -> void:
	for kind in KINDS:
		for players in [1, 3]:
			var a := HllSequenceBot.make(kind, 77, 0.4, players)
			var b := HllSequenceBot.make(kind, 77, 0.4, players)
			assert_int(a.pattern_key).is_equal(b.pattern_key)
			assert_float(a.duration_sec).is_equal(b.duration_sec)


func test_a_hundred_seeds_make_a_hundred_patterns() -> void:
	for kind in KINDS:
		var seen: Dictionary = {}
		for seed_value in 100:
			var sequence := HllSequenceBot.make(kind, seed_value * 7919 + 3, 0.5, 1)
			seen[sequence.pattern_key] = true
		assert_int(seen.size()).is_greater_equal(98)


func test_difficulty_and_party_change_the_pattern() -> void:
	for kind in KINDS:
		var easy := HllSequenceBot.make(kind, 5, 0.0, 1)
		var hard := HllSequenceBot.make(kind, 5, 1.0, 1)
		var team := HllSequenceBot.make(kind, 5, 0.0, 4)
		assert_int(easy.pattern_key).is_not_equal(hard.pattern_key)
		assert_int(easy.pattern_key).is_not_equal(team.pattern_key)


func test_durations_stay_inside_the_bounds() -> void:
	for kind in KINDS:
		for players in [1, 2, 6]:
			for difficulty in [0.0, 0.5, 1.0]:
				var sequence := HllSequenceBot.make(kind, 11, difficulty, players)
				assert_float(sequence.duration_sec).is_between(
					0.5, HllFightSequence.MAX_DURATION_SEC
				)


func test_input_is_refused_before_setup_and_after_finish() -> void:
	for kind in KINDS:
		var fresh := HllSequenceRegistry.create(kind)
		assert_bool(fresh.input({"t": 0.1, "a": fresh.actions()[0]})["accepted"]).is_false()
		assert_float(float(fresh.finish()["score"])).is_equal(0.0)
		var sequence := HllSequenceBot.make(kind, 3, 0.5, 1)
		sequence.finish()
		assert_bool(sequence.input({"t": 0.1, "a": sequence.actions()[0]})["accepted"]).is_false()


func test_malformed_events_are_refused_and_not_logged() -> void:
	for kind in KINDS:
		var sequence := HllSequenceBot.make(kind, 3, 0.5, 2)
		var action := sequence.actions()[0]
		var bad: Array[Dictionary] = [
			{},
			{"t": 1.0},
			{"a": action},
			{"t": "soon", "a": action},
			{"t": -1.0, "a": action},
			{"t": NAN, "a": action},
			{"t": INF, "a": action},
			{"t": 1.0, "a": 5},
			{"t": 1.0, "a": "Not An Action"},
			{"t": 1.0, "a": "zz_unknown"},
			{"t": 1.0, "a": action, "p": 2},
			{"t": 1.0, "a": action, "p": -1},
			{"t": 1.0, "a": action, "p": 1.5},
			{"t": 1.0, "a": action, "v": 1.0e12},
			{"t": 1.0, "a": action, "extra": true},
			{"t": sequence.duration_sec + 5.0, "a": action},
		]
		for event in bad:
			assert_bool(bool(sequence.input(event)["accepted"])).is_false()
		assert_int(sequence.event_count()).is_equal(0)


func test_time_never_goes_back() -> void:
	for kind in KINDS:
		var sequence := HllSequenceBot.make(kind, 4, 0.5, 1)
		var log := HllSequenceBot.perfect_log(sequence)
		assert_int(log.size()).is_greater(1)
		var second := log[1].duplicate()
		var first := log[0]
		assert_bool(bool(sequence.input(first)["accepted"])).is_true()
		second["t"] = float(first["t"]) - 0.5
		assert_bool(bool(sequence.input(second)["accepted"])).is_false()


func test_finish_is_idempotent_and_the_score_is_bounded() -> void:
	for kind in KINDS:
		var sequence := HllSequenceBot.make(kind, 9, 0.5, 1)
		var a := sequence.finish()
		var b := sequence.finish()
		assert_float(float(a["score"])).is_between(0.0, 1.0)
		assert_float(float(a["score"])).is_equal(float(b["score"]))
		assert_bool(a["events"].is_empty()).is_true()


func test_a_good_player_scores_high_and_an_idle_one_low() -> void:
	for kind in KINDS:
		for players in [1, 3]:
			var idle := HllSequenceBot.make(kind, 21, 0.5, players)
			var good := HllSequenceBot.make(kind, 21, 0.5, players)
			HllSequenceBot.play(good, HllSequenceBot.perfect_log(good))
			var idle_score := float(idle.finish()["score"])
			var good_score := float(good.finish()["score"])
			assert_float(good_score).is_greater(0.7)
			assert_float(idle_score).is_less_equal(good_score)


func test_the_host_replay_gets_the_players_score() -> void:
	for kind in KINDS:
		for players in [1, 2]:
			var sequence := HllSequenceBot.make(kind, 31, 0.6, players)
			HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
			var result := sequence.finish()
			var replay := HllSequenceReplay.verify(
				kind, 31, 0.6, _party(players), result["events"], -1.0, float(result["score"])
			)
			assert_bool(bool(replay["ok"])).is_true()
			assert_float(float(replay["score"])).is_equal(float(result["score"]))
			assert_int(int(replay["pattern_key"])).is_equal(sequence.pattern_key)


func test_a_replay_refuses_a_tampered_log() -> void:
	for kind in KINDS:
		var sequence := HllSequenceBot.make(kind, 41, 0.5, 1)
		HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
		var result := sequence.finish()
		var events: Array = result["events"]
		assert_bool(events.is_empty()).is_false()
		# A score the log does not earn.
		var lie := HllSequenceReplay.verify(kind, 41, 0.5, _party(1), [], -1.0, 1.0)
		assert_bool(bool(lie["ok"])).is_false()
		# A log played against another seed's pattern.
		var other := HllSequenceReplay.verify(
			kind, 42, 0.5, _party(1), events, -1.0, float(result["score"])
		)
		(
			assert_bool(
				(
					not bool(other["ok"])
					or absf(float(other["score"]) - float(result["score"])) < 0.0001
				)
			)
			. is_true()
		)
		# An event after the host clock says the round has run.
		var late := HllSequenceReplay.verify(kind, 41, 0.5, _party(1), events, 0.0)
		assert_bool(bool(late["ok"])).is_false()


func test_replay_refuses_unknown_kinds_and_oversized_logs() -> void:
	assert_bool(bool(HllSequenceReplay.verify(&"nope", 1, 0.5, _party(1), [])["ok"])).is_false()
	var flood: Array = []
	for i in HllFightSequence.MAX_EVENTS + 1:
		flood.append({"t": float(i) * 0.01, "a": "pull", "v": 1.0, "p": 0})
	var verdict := HllSequenceReplay.verify(&"mash", 1, 0.5, _party(1), flood)
	assert_bool(bool(verdict["ok"])).is_false()
	(
		assert_str(String(HllSequenceReplay.verify(&"mash", 1, 2.0, _party(1), [])["error"]))
		. is_not_empty()
	)


func test_the_wire_form_round_trips_and_stays_small() -> void:
	for kind in KINDS:
		var sequence := HllSequenceBot.make(kind, 51, 1.0, 4)
		HllSequenceBot.play(sequence, HllSequenceBot.perfect_log(sequence))
		var events: Array = sequence.finish()["events"]
		var wire := HllFightSequence.pack_events(events, sequence.actions())
		assert_str(HllSchema.validate(wire, HllFightSequence.wire_spec())).is_empty()
		assert_int(JSON.stringify(wire).length()).is_less(HllNetCodec.MAX_PAYLOAD_BYTES - 1500)
		var back := HllFightSequence.unpack_events(wire, sequence.actions())
		assert_str(String(back["error"])).is_empty()
		assert_int((back["events"] as Array).size()).is_equal(events.size())
		var replay := HllSequenceReplay.verify_wire(kind, 51, 1.0, _party(4), wire)
		assert_bool(bool(replay["ok"])).is_true()


func test_a_bad_wire_form_is_refused() -> void:
	var actions: Array[String] = ["pull"]
	(
		assert_str(String(HllFightSequence.unpack_events([[1.0, 5, 1.0, 0]], actions)["error"]))
		. is_not_empty()
	)
	(
		assert_str(String(HllFightSequence.unpack_events([[1.0, 0.5, 1.0, 0]], actions)["error"]))
		. is_not_empty()
	)
	assert_str(String(HllFightSequence.unpack_events([[1.0, 0]], actions)["error"])).is_not_empty()
	(
		assert_str(String(HllFightSequence.unpack_events([["a", 0, 1.0, 0]], actions)["error"]))
		. is_not_empty()
	)
	(
		assert_bool(
			bool(
				HllSequenceReplay.verify_wire(&"mash", 1, 0.5, _party(1), [[1.0, 9, 1.0, 0]])["ok"]
			)
		)
		. is_false()
	)
	(
		assert_bool(bool(HllSequenceReplay.verify_wire(&"nope", 1, 0.5, _party(1), [])["ok"]))
		. is_false()
	)


func test_random_input_never_breaks_a_sequence() -> void:
	var rng := HllBattleRng.from_seed(2026)
	for kind in KINDS:
		for round_number in 20:
			var players := rng.range_int(1, 6)
			var sequence := HllSequenceBot.make(kind, rng.next_u32(), rng.next_float(), players)
			var actions := sequence.actions()
			var t := 0.0
			for _i in 400:
				t += rng.next_float() * 0.2
				var event := {
					"t": t,
					"a": actions[rng.range_int(0, actions.size() - 1)],
					"v": float(rng.range_int(-3, 8)) * 0.5,
					"p": rng.range_int(0, players),
				}
				sequence.input(event)
			var result := sequence.finish()
			assert_float(float(result["score"])).is_between(0.0, 1.0)
			assert_int((result["events"] as Array).size()).is_less_equal(
				HllFightSequence.MAX_EVENTS
			)
			# Whatever the sequence took, the host replays to the same score.
			var party := _party(players)
			var replay := HllSequenceReplay.verify(
				kind, sequence.seed_value, sequence.difficulty, party, result["events"]
			)
			assert_bool(bool(replay["ok"])).is_true()
			assert_float(float(replay["score"])).is_equal(float(result["score"]))
