extends GdUnitTestSuite
## Headless harness: thousands of seeded battles with flaky, idle and hostile
## clients. Every run must keep the engine invariants and replay identically.

const SEEDS := 2000
const REPLAY_SEEDS := 150


func test_thousands_of_battles_keep_invariants() -> void:
	var outcomes := {&"won": 0, &"lost": 0}
	var sizes := {}
	var rejected := 0
	var failures: Array[String] = []
	for s in SEEDS:
		var report := HllBattleSim.run(s)
		for problem in report.problems:
			failures.append("seed %d: %s" % [s, problem])
		outcomes[report.outcome] = int(outcomes.get(report.outcome, 0)) + 1
		sizes[report.party_size] = true
		rejected += report.rejected
		assert_int(report.rounds).is_less_equal(HllBattleEngine.MAX_ROUNDS + 1)
	assert_array(failures).is_empty()
	assert_int(int(outcomes[&"won"])).is_greater(0)
	assert_int(int(outcomes[&"lost"])).is_greater(0)
	assert_int(sizes.size()).is_equal(6)
	assert_int(rejected).is_greater(SEEDS)


func test_same_seed_same_log() -> void:
	for s in REPLAY_SEEDS:
		var first := HllBattleSim.run(s)
		var second := HllBattleSim.run(s)
		assert_int(second.digest).is_equal(first.digest)
		assert_int(second.event_count).is_equal(first.event_count)
		assert_str(String(second.outcome)).is_equal(String(first.outcome))


func test_different_seeds_diverge() -> void:
	var digests := {}
	for s in 40:
		digests[HllBattleSim.run(s).digest] = true
	assert_int(digests.size()).is_greater(30)


func test_log_checker_catches_double_action_and_gaps() -> void:
	var bad: Array[Dictionary] = [
		{"seq": 1, "round": 1, "type": &"move_used", "actor": &"baby_0"},
		{"seq": 2, "round": 1, "type": &"move_used", "actor": &"baby_0"},
		{"seq": 4, "round": 1, "type": &"battle_end", "actor": &"x"},
		{"seq": 5, "round": 1, "type": &"heal", "actor": &"x"},
	]
	var problems := HllBattleSim.check_log(bad)
	assert_int(problems.size()).is_equal(3)
	var clean: Array[Dictionary] = [
		{"seq": 1, "round": 1, "type": &"move_used", "actor": &"baby_0"},
		{"seq": 2, "round": 1, "type": &"battle_end", "actor": &"x"},
	]
	assert_array(HllBattleSim.check_log(clean)).is_empty()


func test_invariant_checker_catches_corruption() -> void:
	var engine := HllBattleFixture.engine(3, 2)
	assert_array(engine.check_invariants()).is_empty()
	engine.fighter(&"baby_0").hp = -4
	engine.fighter(&"baby_1").hp = 5000
	engine.fighter(&"baby_1").statuses[&"sticky"] = 99
	assert_int(engine.check_invariants().size()).is_greater_equal(3)


func test_engine_for_is_a_pure_function_of_the_seed() -> void:
	var one := HllBattleSim.engine_for(77)
	var two := HllBattleSim.engine_for(77)
	assert_str(JSON.stringify(one.snapshot())).is_equal(JSON.stringify(two.snapshot()))
	assert_array(one.event_log).is_equal(two.event_log)
