# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Composing the generation-end epilogue: structure, filled tokens, determinism, variety
## across campaigns, the novelty adapter and refused input.

var _catalogue: HllEndingCatalogue
var _token: RegEx


## A stand-in for the shared HllNovelty: every key is stale except the ones listed.
class FakeNovelty:
	extends RefCounted
	var fresh: Dictionary = {}
	var marked: Array[String] = []

	func score(_kind: StringName, key: StringName) -> float:
		return 1.0 if fresh.has(key) else 0.0

	func mark(kind: StringName, key: StringName) -> void:
		marked.append("%s/%s" % [kind, key])


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())
	_token = RegEx.new()
	_token.compile("\\{[a-z_]+\\}")


func _compose(
	rep: HllReputation, cast: HllEndingCast, seed_value: int, novelty: HllEndingNovelty = null
) -> HllEndingComposer.Epilogue:
	var facts := HllEndingFixtures.facts(cast, 30)
	var verdict := HllEndingJudge.judge_party(_catalogue, rep, facts)
	return HllEndingComposer.compose(_catalogue, verdict, rep, cast, facts, seed_value, novelty)


func _played(cast: HllEndingCast) -> HllReputation:
	var rep := HllReputation.new(_catalogue)
	var ids := cast.baby_ids()
	HllEndingFixtures.play(rep, &"vase_toppled", ids[0], 12, 1)
	if ids.size() > 1:
		HllEndingFixtures.play(rep, &"group_hug", ids[1], 12, 1)
	return rep


func test_an_epilogue_has_one_line_per_slot_in_order() -> void:
	var cast := HllEndingFixtures.cast(2, 4)
	var epilogue := _compose(_played(cast), cast, 11)
	assert_bool(epilogue.ok()).is_true()
	var subjects: Array = []
	for line in epilogue.lines:
		subjects.append(line["subject"])
	(
		assert_array(subjects)
		. is_equal(
			[
				"core",
				"parents",
				"baby",
				"baby",
				"dog",
				"neighbours",
				"boss",
				"boss",
				"boss",
				"legacy",
				"legacy",
				"closing",
			]
		)
	)
	assert_str(epilogue.title).is_not_empty()


func test_every_token_is_filled_and_names_appear() -> void:
	var cast := HllEndingFixtures.cast(2, 1)
	var epilogue := _compose(_played(cast), cast, 3)
	var text := epilogue.text()
	assert_object(_token.search(text)).is_null()
	assert_str(text).contains("Pip")
	assert_str(text).contains("Nova")
	assert_str(String(epilogue.lines[2]["text"]) + String(epilogue.lines[7]["text"])).contains(
		"Pip"
	)


func test_a_baby_line_quotes_that_babys_own_deeds() -> void:
	var cast := HllEndingFixtures.cast(1, 0)
	var rep := HllReputation.new(_catalogue)
	HllEndingFixtures.play(rep, &"bookshelf_climb", &"baby_0", 3, 1)
	var found := false
	for seed_value in 40:
		var line := String(_compose(rep, cast, seed_value).lines[2]["text"])
		if line.contains("the Bookshelf Summit") or line.contains("fearless"):
			found = true
	assert_bool(found).is_true()


func test_the_same_seed_and_state_give_the_same_text() -> void:
	var cast := HllEndingFixtures.cast(3, 2)
	var first := _compose(_played(cast), cast, 77).text()
	var second := _compose(_played(cast), cast, 77).text()
	assert_str(second).is_equal(first)


func test_a_different_seed_changes_the_text() -> void:
	var cast := HllEndingFixtures.cast(2, 1)
	var texts: Dictionary = {}
	for seed_value in 20:
		texts[_compose(_played(cast), cast, seed_value).text()] = true
	assert_int(texts.size()).is_greater_equal(18)


func test_no_beat_repeats_inside_one_epilogue_while_the_pool_lasts() -> void:
	var cast := HllEndingFixtures.cast(4, 3)
	var epilogue := _compose(_played(cast), cast, 5)
	var pieces: Dictionary = {}
	for line in epilogue.lines:
		assert_bool(pieces.has(line["piece"])).is_false()
		pieces[line["piece"]] = true


func test_property_two_campaigns_never_share_an_epilogue() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(2026))
	var texts: Dictionary = {}
	var count := HllFuzz.env_iterations(200)
	for i in count:
		var cast := HllEndingFixtures.random_cast(rng, rng.int_in(1, 4))
		var days := rng.int_in(5, 40)
		var rep := HllEndingFixtures.random_campaign(rng, _catalogue, cast, days)
		var facts := HllEndingFixtures.facts(cast, days)
		var verdict := HllEndingJudge.judge_party(_catalogue, rep, facts)
		var epilogue := HllEndingComposer.compose(
			_catalogue, verdict, rep, cast, facts, rng.int_in(0, 1 << 30)
		)
		assert_bool(epilogue.ok()).override_failure_message("campaign %d" % i).is_true()
		assert_object(_token.search(epilogue.text())).is_null()
		texts[epilogue.text()] = true
	assert_int(texts.size()).is_equal(count)


func test_property_every_ending_composes_for_any_cast() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(31))
	var rep := HllReputation.new(_catalogue)
	for id in _catalogue.ending_ids():
		for i in 10:
			var cast := HllEndingFixtures.random_cast(rng)
			var verdict := HllEndingJudge.Verdict.new()
			verdict.ending = id
			var facts := HllEndingFixtures.facts(cast, 1)
			var epilogue := HllEndingComposer.compose(
				_catalogue, verdict, rep, cast, facts, rng.int_in(0, 99999)
			)
			assert_bool(epilogue.ok()).override_failure_message(String(id)).is_true()
			assert_str(String(epilogue.ending)).is_equal(String(id))


func test_the_local_novelty_history_prefers_unseen_cores() -> void:
	var cast := HllEndingFixtures.cast(1, 0)
	var rep := HllReputation.new(_catalogue)
	var novelty := HllEndingNovelty.new()
	var cores: Dictionary = {}
	for seed_value in 3:
		cores[_compose(rep, cast, seed_value, novelty).lines[0]["piece"]] = true
	assert_int(cores.size()).is_equal(3)
	assert_float(novelty.score(HllEndingComposer.NOVELTY_KIND_CORE, &"nothing_yet")).is_equal(1.0)


func test_a_bridged_novelty_source_steers_the_pick_and_is_marked() -> void:
	var fake := FakeNovelty.new()
	fake.fresh[&"suspiciously_normal_b"] = true
	var novelty := HllEndingNovelty.bridge(fake)
	assert_bool(novelty.is_bridged()).is_true()
	var cast := HllEndingFixtures.cast(1, 0)
	var rep := HllReputation.new(_catalogue)
	var hits := 0
	for seed_value in 30:
		if _compose(rep, cast, seed_value, novelty).lines[0]["piece"] == &"suspiciously_normal_b":
			hits += 1
	assert_int(hits).is_equal(30)
	assert_array(fake.marked).contains(["ending_core/suspiciously_normal_b"])
	assert_bool(HllEndingNovelty.bridge(RefCounted.new()).is_bridged()).is_false()


func test_bad_input_is_refused_with_a_reason() -> void:
	var rep := HllReputation.new(_catalogue)
	var good_cast := HllEndingFixtures.cast(1, 0)
	var verdict := HllEndingJudge.judge_party(_catalogue, rep, {})
	var no_verdict := HllEndingJudge.Verdict.new()
	var unknown := HllEndingJudge.Verdict.new()
	unknown.ending = &"no_such_ending"
	var cases: Array[HllEndingComposer.Epilogue] = [
		HllEndingComposer.compose(_catalogue, no_verdict, rep, good_cast, {}, 1),
		HllEndingComposer.compose(_catalogue, unknown, rep, good_cast, {}, 1),
		HllEndingComposer.compose(_catalogue, verdict, rep, null, {}, 1),
		HllEndingComposer.compose(_catalogue, verdict, rep, good_cast, {"weather": 1}, 1),
	]
	for epilogue in cases:
		assert_bool(epilogue.ok()).is_false()
		assert_str(epilogue.problem).is_not_empty()
		assert_array(epilogue.lines).is_empty()


func test_cast_names_are_checked() -> void:
	var empty_babies: Array[Dictionary] = []
	var parents: Array[String] = ["Mom"]
	assert_str(HllEndingCast.make(empty_babies, parents, "Rex").problem()).is_not_empty()
	var babies: Array[Dictionary] = [{"id": &"pip", "name": "Pip"}]
	assert_str(HllEndingCast.make(babies, parents, "Rex").problem()).is_empty()
	var names: Array = ["", "{party}", "x".repeat(25), "50%", "Tab\there", 7]
	for bad: Variant in names:
		assert_str(HllEndingCast.name_problem(bad)).is_not_empty()
	var twins: Array[Dictionary] = [{"id": &"pip", "name": "A"}, {"id": &"pip", "name": "B"}]
	assert_str(HllEndingCast.make(twins, parents, "Rex").problem()).is_not_empty()
	var bad_id: Array[Dictionary] = [{"id": &"Pip!", "name": "Pip"}]
	assert_str(HllEndingCast.make(bad_id, parents, "Rex").problem()).is_not_empty()
	var no_parents: Array[String] = []
	assert_str(HllEndingCast.make(babies, no_parents, "Rex").problem()).is_not_empty()
	var cast := HllEndingCast.make(babies, parents, "Rex")
	cast.generation = 0
	assert_str(cast.problem()).is_not_empty()
