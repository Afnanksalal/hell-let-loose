extends GdUnitTestSuite
## Headless harness: whole boss fights from a seed with three kinds of party, at every
## party size. Every run must keep the engine and boss invariants and replay the same.

const SEEDS := 6
const REPLAY_SEEDS := 12


func test_every_boss_at_every_size_keeps_its_invariants() -> void:
	var failures: Array[String] = []
	var outcomes := {&"won": 0, &"lost": 0}
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		for size in range(1, 7):
			for persona: HllBossSim.Persona in HllBossSim.Persona.values():
				for seed_value in SEEDS:
					var report := HllBossSim.run(seed_value, def, size, persona)
					for problem in report.problems:
						failures.append(
							"%s n%d p%d s%d: %s" % [id, size, persona, seed_value, problem]
						)
					outcomes[report.outcome] = int(outcomes.get(report.outcome, 0)) + 1
					assert_int(report.rounds).is_less_equal(HllBattleEngine.MAX_ROUNDS + 1)
	assert_array(failures).is_empty()
	assert_int(int(outcomes[&"won"])).is_greater(0)
	assert_int(int(outcomes[&"lost"])).is_greater(0)


func test_same_seed_same_fight_for_every_boss_and_persona() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		for persona: HllBossSim.Persona in HllBossSim.Persona.values():
			for seed_value in REPLAY_SEEDS:
				var size := 1 + seed_value % 6
				var first := HllBossSim.run(seed_value, def, size, persona)
				var second := HllBossSim.run(seed_value, def, size, persona)
				assert_int(second.digest).is_equal(first.digest)


func test_adapted_bosses_keep_their_invariants_too() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		for seed_value in 4:
			var memory := HllBossFixture.memory_with_fights(6)
			memory.record_move_use(&"diaper_bomb", 40)
			memory.record_move_use(&"spit_up_splash", 20)
			var report := HllBossSim.run(
				seed_value, def, 1 + seed_value, HllBossSim.Persona.SMART, memory
			)
			assert_array(report.problems).is_empty()


func test_a_boss_with_a_choice_never_announces_the_same_move_twice_in_a_row() -> void:
	for seed_value in 10:
		var battle := HllBossFixture.start(HllBossFixture.simple_def(), 3, seed_value)
		var previous: StringName = &""
		for _i in 8:
			var choice := battle.plan.choice.id
			assert_str(String(choice)).is_not_equal(String(previous))
			previous = choice
			HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)


func test_every_boss_shows_a_varied_set_of_moves_over_a_few_fights() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		var seen: Dictionary = {}
		for seed_value in 8:
			for persona: HllBossSim.Persona in HllBossSim.Persona.values():
				var report := HllBossSim.run(seed_value, def, 2 + seed_value % 4, persona)
				for key: Variant in report.intents:
					seen[key] = true
		assert_int(seen.size()).is_greater_equal(4)
