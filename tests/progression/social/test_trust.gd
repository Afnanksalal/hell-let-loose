# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Trust per relationship: types from roles, causes with daily caps, readable reasons, decay
## toward a resting value, gates that open and close with a margin, and the saved section.

const STATUS := HllSocialResult.Status

var data: HllSocialData
var trust: HllTrust


func before_test() -> void:
	data = HllSocialSamples.data()
	trust = HllTrust.new(data)


func _pair(a: StringName = &"ana", b: StringName = &"bo") -> void:
	assert_bool(trust.ensure(a, &"baby", b, &"baby", 1).ok()).is_true()


func _apply(
	cause: StringName, day: int = 1, a: StringName = &"ana", b: StringName = &"bo"
) -> HllSocialResult:
	return trust.apply(a, b, cause, HllSocialSamples.event_id(), day)


func test_two_roles_make_a_relationship_type() -> void:
	assert_str(trust.type_for(&"baby", &"baby")).is_equal("baby_baby")
	assert_str(trust.type_for(&"dog", &"baby")).is_equal("baby_dog")
	assert_str(trust.type_for(&"parent", &"baby")).is_equal("baby_parent")
	assert_str(trust.type_for(&"neighbour", &"parent")).is_equal("parent_neighbour")
	assert_str(trust.type_for(&"dog", &"dog")).is_empty()
	assert_str(trust.type_for(&"cat", &"baby")).is_empty()


func test_a_relationship_starts_at_its_types_trust_and_ensure_is_idempotent() -> void:
	var made := trust.ensure(&"bo", &"baby", &"ana", &"baby", 3)
	assert_bool(made.data["created"]).is_true()
	assert_str(made.data["key"]).is_equal("ana|bo")
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(25)
	assert_int(trust.value_of(&"bo", &"ana")).is_equal(25)
	var again := trust.ensure(&"ana", &"baby", &"bo", &"baby", 9)
	assert_bool(again.data["created"]).is_false()
	assert_int(trust.relations.size()).is_equal(1)
	assert_int(trust.relations["ana|bo"]["last_change_day"]).is_equal(3)


func test_bad_relationships_are_refused() -> void:
	assert_int(trust.ensure(&"ana", &"baby", &"ana", &"baby", 1).status).is_equal(STATUS.INVALID)
	assert_int(trust.ensure(&"Ana", &"baby", &"bo", &"baby", 1).status).is_equal(STATUS.INVALID)
	assert_int(trust.ensure(&"ana", &"baby", &"bo", &"baby", -1).status).is_equal(STATUS.INVALID)
	assert_int(trust.ensure(&"rex", &"dog", &"mia", &"dog", 1).status).is_equal(STATUS.NOT_ALLOWED)
	_pair()
	assert_int(trust.ensure(&"ana", &"baby", &"bo", &"dog", 1).status).is_equal(STATUS.INVALID)
	assert_int(trust.relations.size()).is_equal(1)


func test_there_is_room_for_only_so_many_relationships() -> void:
	var cap := int(data.trust["max_relations"])
	for i in cap:
		(
			assert_bool(trust.ensure(&"ana", &"baby", StringName("kid_%d" % i), &"baby", 1).ok())
			. is_true()
		)
	assert_int(trust.ensure(&"ana", &"baby", &"kid_extra", &"baby", 1).status).is_equal(
		STATUS.LIMIT
	)


func test_a_cause_changes_trust_and_keeps_a_readable_reason() -> void:
	_pair()
	var result := _apply(&"shared_snack", 2)
	assert_bool(result.ok()).is_true()
	assert_int(result.data["delta"]).is_equal(6)
	assert_int(result.data["value"]).is_equal(31)
	assert_str(result.data["tier"]).is_equal("playmates")
	var story := trust.explain(&"ana", &"bo")
	assert_str(story[0]).contains("Playmates")
	assert_str(story[story.size() - 1]).is_equal("Day 2: ana and bo shared a snack (+6)")


func test_a_cause_that_does_not_fit_the_relationship_is_refused() -> void:
	_pair()
	assert_int(_apply(&"pulled_tail").status).is_equal(STATUS.NOT_ALLOWED)
	assert_int(_apply(&"no_such_cause").status).is_equal(STATUS.UNKNOWN)
	assert_int(trust.apply(&"ana", &"cy", &"shared_snack", "t_ev_1", 1).status).is_equal(
		STATUS.UNKNOWN
	)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(25)


func test_an_event_id_counts_once() -> void:
	_pair()
	var first := trust.apply(&"ana", &"bo", &"shared_snack", "t_same", 1)
	var again := trust.apply(&"ana", &"bo", &"shared_snack", "t_same", 1)
	assert_bool(first.ok()).is_true()
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_bool(again.duplicate).is_true()
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(31)


func test_a_cause_has_a_daily_cap_and_a_new_day_resets_it() -> void:
	_pair()
	assert_bool(_apply(&"shared_snack", 1).ok()).is_true()
	assert_bool(_apply(&"shared_snack", 1).ok()).is_true()
	var capped := _apply(&"shared_snack", 1)
	assert_int(capped.status).is_equal(STATUS.LIMIT)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(37)
	assert_bool(_apply(&"shared_snack", 2).ok()).is_true()
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(43)


func test_trust_stays_between_zero_and_one_hundred() -> void:
	_pair()
	for day in range(1, 60):
		_apply(&"shared_snack", day)
		_apply(&"covered_for", day)
		_apply(&"fought_together", day)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(100)
	for day in range(60, 120):
		_apply(&"stole_a_toy", day)
		_apply(&"told_on", day)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(0)


func test_a_size_override_must_keep_the_direction_and_stay_small() -> void:
	_pair()
	assert_int(trust.apply(&"ana", &"bo", &"shared_snack", "t_o1", 1, -3).status).is_equal(
		STATUS.INVALID
	)
	assert_int(trust.apply(&"ana", &"bo", &"shared_snack", "t_o2", 1, 31).status).is_equal(
		STATUS.INVALID
	)
	var ok := trust.apply(&"ana", &"bo", &"shared_snack", "t_o3", 1, 2)
	assert_int(ok.data["delta"]).is_equal(2)


func test_a_gate_opens_at_its_threshold_and_closes_only_a_margin_below() -> void:
	_pair()
	assert_bool(trust.is_open(&"ana", &"bo", &"snack_swap")).is_true()
	assert_bool(trust.is_open(&"ana", &"bo", &"team_combos")).is_false()
	_apply(&"shared_snack", 1)
	_apply(&"shared_snack", 1)
	var opened := _apply(&"covered_for", 2)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(45)
	assert_array(opened.data["opened"]).contains_exactly(["team_combos"])
	_apply(&"stole_a_toy", 3)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(39)
	assert_bool(trust.is_open(&"ana", &"bo", &"team_combos")).is_true()
	var closed := _apply(&"told_on", 3)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(31)
	assert_array(closed.data["closed"]).contains_exactly(["team_combos"])
	assert_bool(trust.is_open(&"ana", &"bo", &"team_combos")).is_false()


func test_a_gate_with_a_maximum_is_open_only_while_trust_is_low() -> void:
	assert_bool(trust.ensure(&"ana", &"baby", &"mum", &"parent", 1).ok()).is_true()
	assert_bool(trust.is_open(&"ana", &"mum", &"sneaky_escape")).is_true()
	assert_bool(trust.is_open(&"ana", &"mum", &"unsupervised_jam")).is_false()
	var up := trust.apply(&"ana", &"mum", &"covered_for", "t_p1", 1)
	trust.apply(&"ana", &"mum", &"bedtime_cooperation", "t_p2", 1)
	trust.apply(&"ana", &"mum", &"gave_gift", "t_p3", 1)
	assert_int(up.data["value"]).is_equal(38)
	assert_int(trust.value_of(&"ana", &"mum")).is_equal(49)
	assert_bool(trust.is_open(&"ana", &"mum", &"sneaky_escape")).is_false()
	assert_bool(trust.is_open(&"ana", &"mum", &"story_time")).is_true()


func test_a_closed_gate_says_how_far_off_it_is() -> void:
	_pair()
	var why := trust.why(&"ana", &"bo", &"team_combos")
	assert_str(why).contains("closed")
	assert_str(why).contains("needs trust 40 (now 25, 15 to go)")
	var open := trust.why(&"ana", &"bo", &"snack_swap")
	assert_str(open).contains("open")
	assert_str(trust.why(&"ana", &"bo", &"nonsense")).is_empty()
	assert_str(trust.why(&"ana", &"zed", &"snack_swap")).is_empty()


func test_a_maximum_gate_explains_what_closed_it() -> void:
	trust.ensure(&"ana", &"baby", &"mum", &"parent", 1)
	trust.apply(&"ana", &"mum", &"covered_for", "t_q1", 1)
	trust.apply(&"ana", &"mum", &"bedtime_cooperation", "t_q2", 1)
	trust.apply(&"ana", &"mum", &"gave_gift", "t_q3", 1)
	assert_str(trust.why(&"ana", &"mum", &"sneaky_escape")).contains(
		"only while trust is 40 or lower"
	)


func test_the_latest_reasons_are_kept_newest_first() -> void:
	_pair()
	for i in 10:
		_apply(&"gave_gift", i + 1)
	var story := trust.explain(&"ana", &"bo")
	var kept := int(data.trust["reasons_kept"])
	assert_int((trust.relations["ana|bo"]["reasons"] as Array).size()).is_equal(kept)
	assert_str(story[story.size() - kept]).contains("Day 10")
	assert_str(story[story.size() - 1]).contains("Day 5")


func test_an_idle_bond_drifts_down_but_never_below_a_share_of_its_peak() -> void:
	_pair()
	for day in range(1, 8):
		_apply(&"shared_snack", day)
		_apply(&"covered_for", day)
	var peak := trust.value_of(&"ana", &"bo")
	assert_int(peak).is_greater(60)
	for day in range(8, 80):
		trust.end_day(day)
	var floor_value := maxi(20, int(float(peak) * 0.5))
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(floor_value)
	assert_str("\n".join(trust.explain(&"ana", &"bo"))).contains("drifted apart")


func test_a_bond_does_not_drift_during_the_grace_period() -> void:
	_pair()
	_apply(&"shared_snack", 1)
	trust.end_day(2)
	trust.end_day(3)
	trust.end_day(4)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(31)
	trust.end_day(5)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(29)


func test_a_grudge_slowly_heals_toward_rest() -> void:
	_pair()
	for day in range(1, 6):
		_apply(&"told_on", day)
		_apply(&"stole_a_toy", day)
	assert_int(trust.value_of(&"ana", &"bo")).is_less(10)
	var low := trust.value_of(&"ana", &"bo")
	for day in range(6, 60):
		trust.end_day(day)
	assert_int(trust.value_of(&"ana", &"bo")).is_equal(20)
	assert_int(low).is_less(20)
	assert_str("\n".join(trust.explain(&"ana", &"bo"))).contains("slowly forgave")


func test_drift_that_closes_a_gate_is_reported() -> void:
	_pair()
	for day in range(1, 5):
		_apply(&"shared_snack", day)
		_apply(&"covered_for", day)
	assert_bool(trust.is_open(&"ana", &"bo", &"team_combos")).is_true()
	var closed := 0
	for day in range(5, 100):
		for change in trust.end_day(day):
			if not bool(change["opened"]):
				closed += 1
	assert_int(closed).is_greater(0)


func test_the_section_saves_validates_and_loads_the_same() -> void:
	_pair()
	trust.ensure(&"ana", &"baby", &"rex", &"dog", 1)
	_apply(&"shared_snack", 2)
	trust.end_day(9)
	var saved := trust.to_dict()
	assert_str(HllTrust.problem_with(saved, data)).is_empty()
	var loaded := HllTrust.from_dict(saved, data)
	assert_dict(loaded.to_dict()).is_equal(saved)
	assert_str(HllTrust.problem_with(HllTrust.empty_dict(), data)).is_empty()
	assert_int(loaded.apply(&"ana", &"bo", &"shared_snack", "t_after", 10).status).is_equal(
		STATUS.OK
	)


func test_a_duplicate_survives_a_save() -> void:
	_pair()
	trust.apply(&"ana", &"bo", &"shared_snack", "t_keep", 1)
	var loaded := HllTrust.from_dict(trust.to_dict(), data)
	assert_int(loaded.apply(&"ana", &"bo", &"shared_snack", "t_keep", 1).status).is_equal(
		STATUS.DUPLICATE
	)


func test_a_damaged_section_is_refused_with_a_reason() -> void:
	_pair()
	_apply(&"shared_snack", 2)
	var good := trust.to_dict()
	var cases: Array[Array] = [
		[["relations", "ana|bo", "type"], "baby_cat", "unknown type"],
		[["relations", "ana|bo", "value"], 101, "value"],
		[["relations", "ana|bo", "peak"], 1, "peak is below"],
		[["relations", "ana|bo", "open"], ["ghost_gate"], "unknown gate"],
		[["relations", "ana|bo", "caps"], {"ghost": 1}, "unknown cause"],
		[
			["relations", "ana|bo", "reasons"],
			[{"day": 1, "cause": "ghost", "delta": 1}],
			"unknown reason"
		],
		[["relations", "ana|bo", "a"], "zed", "sorted ids"],
		[["relations", "ana|bo", "extra"], 1, "not allowed"],
		[["processed"], {"x": -1}, "processed"],
	]
	for entry in cases:
		var broken := good.duplicate(true)
		var node: Variant = broken
		var path: Array = entry[0]
		for i in path.size() - 1:
			node = node[path[i]]
		node[path[path.size() - 1]] = entry[1]
		assert_str(HllTrust.problem_with(broken, data)).contains(entry[2])


func test_fuzzed_sections_never_load_unless_valid() -> void:
	_pair()
	_apply(&"shared_snack", 2)
	var rng := HllTestRng.new(52)
	var good := trust.to_dict()
	for i in 200:
		var broken := good.duplicate(true)
		broken[rng.pick(broken.keys())] = HllFuzz.random_variant(rng, 2)
		if HllTrust.problem_with(broken, data).is_empty():
			var loaded := HllTrust.from_dict(broken, data)
			assert_str(HllTrust.problem_with(loaded.to_dict(), data)).is_empty()


func test_a_seeded_random_history_keeps_every_invariant_and_replays_the_same() -> void:
	var causes: Array = data.trust["causes"].keys()
	causes.sort()
	var finals: Array[Dictionary] = []
	for run in 2:
		var rng := HllTestRng.new(91)
		var t := HllTrust.new(data)
		t.ensure(&"ana", &"baby", &"bo", &"baby", 1)
		t.ensure(&"ana", &"baby", &"rex", &"dog", 1)
		t.ensure(&"ana", &"baby", &"mum", &"parent", 1)
		var partners: Array[StringName] = [&"bo", &"rex", &"mum"]
		for step in 400:
			var day := 1 + (step >> 2)
			var other: StringName = rng.pick(partners)
			t.apply(&"ana", other, rng.pick(causes), "t_prop_%d" % step, day)
			if step % 4 == 3:
				t.end_day(day)
			for key: String in t.relations:
				var record: Dictionary = t.relations[key]
				assert_int(record["value"]).is_between(0, 100)
				assert_int(record["peak"]).is_greater_equal(record["value"])
				assert_int((record["reasons"] as Array).size()).is_less_equal(6)
				for cause: String in record["caps"]:
					assert_int(record["caps"][cause]).is_less_equal(
						data.trust["causes"][cause]["daily_cap"]
					)
			assert_str(HllTrust.problem_with(t.to_dict(), data)).is_empty()
		finals.append(t.to_dict())
	assert_dict(finals[0]).is_equal(finals[1])
