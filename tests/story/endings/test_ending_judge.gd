# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Which ending a party earns: qualifying, scoring, ties, the fallback, facts and a seeded
## property test that every state has exactly one valid, repeatable ending.

const PIP := &"pip"

var _catalogue: HllEndingCatalogue


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())


func _verdict(rep: HllReputation, facts: Dictionary = {}) -> HllEndingJudge.Verdict:
	return HllEndingJudge.judge_party(_catalogue, rep, facts)


func _scope(axes: Dictionary, tags: Dictionary = {}) -> HllEndingRules.Scope:
	var scope := HllEndingRules.Scope.new()
	scope.axes = axes
	scope.tags = tags
	return scope


func test_the_shipped_catalogue_has_at_least_ten_endings_and_one_fallback() -> void:
	assert_int(_catalogue.ending_ids().size()).is_greater_equal(10)
	assert_str(String(_catalogue.fallback_id())).is_equal("suspiciously_normal")


func test_a_party_that_did_nothing_gets_the_fallback() -> void:
	var verdict := _verdict(HllReputation.new(_catalogue))
	assert_bool(verdict.ok()).is_true()
	assert_str(String(verdict.ending)).is_equal("suspiciously_normal")
	assert_int(verdict.qualifying.size()).is_equal(1)


func test_breaking_things_every_day_earns_the_great_flood() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"vase_toppled", PIP, 10, 1)
	assert_str(String(_verdict(rep).ending)).is_equal("the_great_flood")


func test_sneaking_every_night_earns_ghost_ninjas() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"dawn_clean", PIP, 15, 1)
	assert_str(String(_verdict(rep).ending)).is_equal("ghost_ninjas")


func test_feeding_the_dog_in_secret_makes_the_dog_mayor() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"dog_fed_secretly", PIP, 12, 1)
	assert_str(String(_verdict(rep).ending)).is_equal("mayor_biscuit")


func test_chaos_and_stealth_together_beat_either_alone() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"vase_toppled", PIP, 7, 1)
	HllEndingFixtures.play(rep, &"hide_and_freeze", PIP, 17, 8)
	var verdict := _verdict(rep)
	assert_str(String(verdict.ending)).is_equal("nobody_saw_anything")


func test_two_boss_wins_and_bravery_make_tiny_legends() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"boss_defeated", PIP, 2, 1)
	HllEndingFixtures.play(rep, &"battle_won", PIP, 10, 3)
	assert_str(String(_verdict(rep).ending)).is_equal("tiny_legends")


func test_a_mean_streak_earns_the_tiny_tyrants() -> void:
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"dog_blamed", PIP, 16, 1)
	assert_str(String(_verdict(rep).ending)).is_equal("tiny_tyrants")


func test_every_ending_but_the_fallback_needs_a_real_deed() -> void:
	for id in _catalogue.ending_ids():
		var ending := _catalogue.ending(id)
		assert_bool(ending.requirements.is_empty()).is_equal(ending.fallback)


func test_a_higher_score_wins_among_qualifying_endings() -> void:
	var verdict := HllEndingJudge.judge(_catalogue, _scope({&"chaos": 500, &"sneakiness": 300}))
	var ids: Array = []
	for entry in verdict.qualifying:
		ids.append(String(entry["id"]))
	assert_array(ids).contains(["the_great_flood", "ghost_ninjas", "nobody_saw_anything"])
	assert_str(String(verdict.ending)).is_equal("nobody_saw_anything")
	for i in range(1, verdict.qualifying.size()):
		assert_int(int(verdict.qualifying[i]["score"])).is_less_equal(
			int(verdict.qualifying[i - 1]["score"])
		)


func test_equal_scores_go_to_priority_then_to_the_lower_id() -> void:
	var catalogue := HllEndingCatalogue.new()
	catalogue.endings[&"zed"] = _ending(&"zed", 0, false)
	catalogue.endings[&"abe"] = _ending(&"abe", 0, false)
	catalogue.endings[&"fallback"] = _ending(&"fallback", 0, true)
	var scope := _scope({&"chaos": 10})
	assert_str(String(HllEndingJudge.judge(catalogue, scope).ending)).is_equal("abe")
	(catalogue.endings[&"zed"] as HllEnding).priority = 1
	assert_str(String(HllEndingJudge.judge(catalogue, scope).ending)).is_equal("zed")


func _ending(id: StringName, priority: int, fallback: bool) -> HllEnding:
	var ending := HllEnding.new()
	ending.id = id
	ending.priority = priority
	ending.fallback = fallback
	if not fallback:
		ending.requirements = [{"axis": "chaos", "min": 1}]
		ending.affinity = {"chaos": 1}
	return ending


func test_the_fallback_never_wins_when_another_ending_qualifies() -> void:
	var verdict := HllEndingJudge.judge(_catalogue, _scope({&"kindness": -1000}))
	assert_str(String(verdict.ending)).is_equal("tiny_tyrants")
	for entry in verdict.qualifying:
		assert_str(String(entry["id"])).is_not_equal("suspiciously_normal")


func test_a_catalogue_without_a_single_fallback_has_no_verdict() -> void:
	var catalogue := HllEndingCatalogue.new()
	catalogue.endings[&"abe"] = _ending(&"abe", 0, false)
	var verdict := HllEndingJudge.judge(catalogue, _scope({}))
	assert_bool(verdict.ok()).is_false()
	assert_str(verdict.problem).is_not_empty()
	catalogue.endings[&"one"] = _ending(&"one", 0, true)
	catalogue.endings[&"two"] = _ending(&"two", 0, true)
	assert_bool(HllEndingJudge.judge(catalogue, _scope({})).ok()).is_false()


func test_bad_facts_are_refused() -> void:
	var rep := HllReputation.new(_catalogue)
	var bad: Array[Dictionary] = [
		{"weather": 3},
		{"days_played": -1},
		{"days_played": "ten"},
		{"bosses_defeated": 1.5},
		{"days_played": HllEndingRules.COUNT_LIMIT + 1},
	]
	for facts in bad:
		var verdict := _verdict(rep, facts)
		assert_bool(verdict.ok()).is_false()
		assert_str(String(verdict.ending)).is_empty()
	assert_bool(_verdict(rep, {"days_played": 40, "babies": 2}).ok()).is_true()


func test_property_every_state_earns_one_valid_repeatable_ending() -> void:
	var seed_value := HllFuzz.env_seed(4242)
	var rng := HllTestRng.new(seed_value)
	var ids := _catalogue.ending_ids()
	var axes := _catalogue.axis_ids()
	var tags := _catalogue.tag_ids()
	var seen: Dictionary = {}
	for i in HllFuzz.env_iterations(1500):
		var scope := HllEndingRules.Scope.new()
		for axis in axes:
			if rng.chance(0.7):
				scope.axes[axis] = rng.int_in(-HllEndingRules.AXIS_LIMIT, HllEndingRules.AXIS_LIMIT)
		for tag in tags:
			if rng.chance(0.5):
				scope.tags[tag] = rng.int_in(0, 40)
		scope.facts[&"bosses_defeated"] = rng.int_in(0, 5)
		var verdict := HllEndingJudge.judge(_catalogue, scope)
		var where := "seed %d iteration %d" % [seed_value, i]
		assert_bool(verdict.ok()).override_failure_message(where).is_true()
		assert_bool(ids.has(verdict.ending)).override_failure_message(where).is_true()
		var ending := _catalogue.ending(verdict.ending)
		assert_bool(HllEndingRules.all_hold(ending.requirements, scope)).is_true()
		var again := HllEndingJudge.judge(_catalogue, scope)
		assert_str(String(again.ending)).is_equal(String(verdict.ending))
		seen[verdict.ending] = true
	assert_int(seen.size()).override_failure_message("%s" % [seen.keys()]).is_greater_equal(6)


func test_property_random_campaigns_always_end() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(99))
	for i in HllFuzz.env_iterations(60):
		var cast := HllEndingFixtures.random_cast(rng)
		var days := rng.int_in(0, 40)
		var rep := HllEndingFixtures.random_campaign(rng, _catalogue, cast, days)
		var verdict := _verdict(rep, HllEndingFixtures.facts(cast, days))
		assert_bool(verdict.ok()).is_true()
		assert_bool(_catalogue.ending_ids().has(verdict.ending)).is_true()
