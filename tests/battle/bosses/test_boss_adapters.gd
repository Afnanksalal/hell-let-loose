extends GdUnitTestSuite
## The adapters in front of the novelty history, the unlock list and the fight
## sequence framework, until those modules are connected.


class FakeNovelty:
	extends RefCounted
	var marks: Array[String] = []
	var scores: Dictionary = {}

	func score(kind: StringName, key: StringName) -> float:
		return float(scores.get("%s|%s" % [kind, key], 0.5))

	func mark(kind: StringName, key: StringName) -> void:
		marks.append("%s|%s" % [kind, key])


class FakeUnlocks:
	extends RefCounted
	var open: Dictionary = {}
	var grants: Array[String] = []

	func is_unlocked(id: StringName) -> bool:
		return open.has(id)

	func grant(id: StringName, cause: StringName) -> void:
		open[id] = true
		grants.append("%s:%s" % [id, cause])


class Unrelated:
	extends RefCounted


# --- novelty ---------------------------------------------------------------------


func test_local_novelty_is_one_for_new_things_and_falls_with_each_pick() -> void:
	var novelty := HllBossNovelty.local(HllBossMemory.new())
	assert_float(novelty.score(&"k", &"a")).is_equal(1.0)
	novelty.mark(&"k", &"a")
	assert_float(novelty.score(&"k", &"a")).is_equal(0.5)
	novelty.mark(&"k", &"a")
	assert_float(novelty.score(&"k", &"a")).is_equal_approx(1.0 / 3.0, 0.0001)
	assert_float(novelty.score(&"k", &"b")).is_equal(1.0)
	assert_float(novelty.score(&"other", &"a")).is_equal(1.0)


func test_local_novelty_is_kept_in_the_save_section() -> void:
	var memory := HllBossMemory.new()
	HllBossNovelty.local(memory).mark(&"k", &"a")
	var back := HllBossMemory.from_dict(memory.to_dict())
	assert_float(HllBossNovelty.local(back).score(&"k", &"a")).is_equal(0.5)


func test_an_external_novelty_source_takes_over_and_scores_are_clamped() -> void:
	var fake := FakeNovelty.new()
	fake.scores["k|a"] = 7.0
	fake.scores["k|b"] = -3.0
	var memory := HllBossMemory.new()
	var novelty := HllBossNovelty.with_source(memory, fake)
	assert_float(novelty.score(&"k", &"a")).is_equal(1.0)
	assert_float(novelty.score(&"k", &"b")).is_equal(0.0)
	assert_float(novelty.score(&"k", &"c")).is_equal(0.5)
	novelty.mark(&"k", &"a")
	assert_array(fake.marks).is_equal(["k|a"])
	assert_dict(memory.novelty).is_empty()


func test_a_source_without_the_interface_is_ignored() -> void:
	var memory := HllBossMemory.new()
	assert_object(HllBossNovelty.with_source(memory, Unrelated.new()).source).is_null()
	assert_object(HllBossNovelty.with_source(memory, null).source).is_null()


# --- unlocks ---------------------------------------------------------------------


func test_an_empty_unlock_id_is_always_open() -> void:
	assert_bool(HllBossUnlocks.local(HllBossMemory.new()).is_unlocked(&"")).is_true()


func test_local_unlocks_grant_once_and_keep_the_first_cause() -> void:
	var memory := HllBossMemory.new()
	var unlocks := HllBossUnlocks.local(memory)
	assert_bool(unlocks.is_unlocked(&"room_closet")).is_false()
	unlocks.grant(&"room_closet", &"first")
	unlocks.grant(&"room_closet", &"second")
	assert_bool(unlocks.is_unlocked(&"room_closet")).is_true()
	assert_str(String(memory.unlocks["room_closet"])).is_equal("first")
	unlocks.grant(&"", &"nothing")
	assert_int(memory.unlocks.size()).is_equal(1)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()


func test_external_unlocks_decide_and_receive_grants() -> void:
	var fake := FakeUnlocks.new()
	var memory := HllBossMemory.new()
	var unlocks := HllBossUnlocks.with_source(memory, fake)
	assert_bool(unlocks.is_unlocked(&"room_closet")).is_false()
	unlocks.grant(&"room_closet", &"test")
	unlocks.grant(&"room_closet", &"again")
	assert_bool(unlocks.is_unlocked(&"room_closet")).is_true()
	assert_array(fake.grants).is_equal(["room_closet:test"])
	assert_dict(memory.unlocks).is_empty()


func test_a_source_without_the_unlock_interface_is_ignored() -> void:
	assert_object(HllBossUnlocks.with_source(HllBossMemory.new(), Unrelated.new()).source).is_null()


func test_the_local_unlock_list_stops_at_its_cap() -> void:
	var memory := HllBossMemory.new()
	var unlocks := HllBossUnlocks.local(memory)
	for i in HllBossMemory.MAX_ENTRIES + 10:
		unlocks.grant(StringName("unlock_%d" % i), &"test")
	assert_int(memory.unlocks.size()).is_equal(HllBossMemory.MAX_ENTRIES)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()


# --- fight sequences -------------------------------------------------------------


func _sequences(known: Array[StringName] = []) -> HllBossSequences:
	var memory := HllBossMemory.new()
	return HllBossSequences.create(memory, HllBossNovelty.local(memory), known)


func test_without_the_framework_every_id_falls_back_to_the_rhythm_lanes() -> void:
	var sequences := _sequences()
	assert_str(String(sequences.resolve(&"tug_of_war"))).is_equal("rhythm_lanes")
	assert_str(String(sequences.pick([&"tug_of_war", &"match_pairs"], &""))).is_equal(
		"rhythm_lanes"
	)


func test_with_the_framework_known_ids_are_used_and_unknown_ones_fall_back() -> void:
	var sequences := _sequences([&"tug_of_war", &"match_pairs"])
	assert_str(String(sequences.resolve(&"tug_of_war"))).is_equal("tug_of_war")
	assert_str(String(sequences.resolve(&"not_a_sequence"))).is_equal("rhythm_lanes")


func test_picking_prefers_what_was_seen_least_and_skips_the_last_one() -> void:
	var sequences := _sequences([&"a", &"b", &"c"])
	var seen: Array[StringName] = []
	var previous: StringName = &""
	for _i in 6:
		previous = sequences.pick([&"a", &"b", &"c"], previous)
		seen.append(previous)
	assert_array(seen).is_equal([&"a", &"b", &"c", &"a", &"b", &"c"])
	assert_int(int(sequences.memory.sequences["a"])).is_equal(2)


func test_a_single_candidate_is_used_even_when_it_was_the_last() -> void:
	var sequences := _sequences([&"a"])
	assert_str(String(sequences.pick([&"a"], &"a"))).is_equal("a")


func test_no_candidates_give_the_fallback() -> void:
	assert_str(String(_sequences([&"a"]).pick([], &""))).is_equal("rhythm_lanes")
