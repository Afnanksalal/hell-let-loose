# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The reputation event API: what a report changes, and every refusal changing nothing.

const PIP := &"pip"
const BO := &"bo"

var _catalogue: HllEndingCatalogue


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())


func _fresh() -> HllReputation:
	return HllReputation.new(_catalogue)


func test_a_trigger_moves_the_actor_and_counts_the_deed() -> void:
	var rep := _fresh()
	var result := rep.observe(&"household.break_vase", PIP, 1)
	assert_bool(result.ok()).is_true()
	assert_str(String(result.action)).is_equal("vase_toppled")
	assert_int(rep.actor_axis(PIP, &"chaos")).is_equal(30)
	assert_int(rep.actor_axis(PIP, &"sneakiness")).is_equal(-5)
	assert_int(int(result.changes[&"chaos"])).is_equal(30)
	assert_str(String(rep.top_action(PIP))).is_equal("vase_toppled")
	assert_int(rep.recorded).is_equal(1)


func test_observe_any_takes_the_most_specific_known_trigger() -> void:
	var rep := _fresh()
	var triggers: Array[StringName] = [&"household.take.cookie", &"household.take"]
	assert_str(String(rep.observe_any(triggers, PIP, 1).action)).is_equal("cookie_pilfered")
	var unknown: Array[StringName] = [&"household.take.spoon", &"household.take"]
	var refused := rep.observe_any(unknown, PIP, 1)
	assert_int(refused.status).is_equal(HllReputation.Status.UNKNOWN_TRIGGER)


func test_the_party_value_is_the_average_over_the_party() -> void:
	var rep := _fresh()
	rep.record(&"vase_toppled", PIP, 1)
	rep.record(&"vase_toppled", PIP, 1)
	assert_int(rep.axis(&"chaos")).is_equal(60)
	rep.record(&"power_nap", BO, 1)
	assert_int(rep.axis(&"chaos")).is_equal(26)
	var scope := rep.party_scope({&"babies": 4})
	assert_int(int(scope.axes[&"chaos"])).is_equal(13)
	assert_int(int(scope.tags[&"breakage"])).is_equal(1)


func test_the_daily_cap_stops_farming_until_the_next_day() -> void:
	var rep := _fresh()
	assert_bool(rep.record(&"vase_toppled", PIP, 3).ok()).is_true()
	assert_bool(rep.record(&"vase_toppled", PIP, 3).ok()).is_true()
	var capped := rep.record(&"vase_toppled", PIP, 3)
	assert_int(capped.status).is_equal(HllReputation.Status.DAILY_CAP)
	assert_int(rep.actor_axis(PIP, &"chaos")).is_equal(60)
	assert_bool(rep.record(&"vase_toppled", BO, 3).ok()).is_true()
	assert_bool(rep.record(&"vase_toppled", PIP, 4).ok()).is_true()
	assert_int(rep.actor_axis(PIP, &"chaos")).is_equal(90)


func test_a_repeated_source_key_counts_once() -> void:
	var rep := _fresh()
	assert_bool(rep.observe(&"battle.boss.defeated", PIP, 2, "reward:1:2:sock").ok()).is_true()
	var again := rep.observe(&"battle.boss.defeated", PIP, 2, "reward:1:2:sock")
	assert_int(again.status).is_equal(HllReputation.Status.DUPLICATE)
	assert_int(rep.actor_axis(PIP, &"bravery")).is_equal(30)


func test_old_keys_are_forgotten_past_the_limit() -> void:
	var rep := _fresh()
	for i in HllReputation.MAX_KEYS + 5:
		rep.observe(&"household.hide", StringName("b%d" % (i % 8)), i, "k%d" % i)
	assert_int(rep.keys.size()).is_equal(HllReputation.MAX_KEYS)
	assert_str(rep.keys[0]).is_equal("k5")


func test_refusals_change_nothing() -> void:
	var rep := _fresh()
	rep.record(&"group_hug", PIP, 5)
	var before := rep.to_dict()
	var cases: Array[HllReputation.Result] = [
		rep.observe(&"household.juggle", PIP, 5),
		rep.record(&"no_such_action", PIP, 5),
		rep.record(&"group_hug", &"Not An Id", 5),
		rep.record(&"group_hug", PIP, 4),
		rep.record(&"group_hug", PIP, -1),
		rep.record(&"group_hug", PIP, HllReputation.MAX_DAY + 1),
		rep.record(&"group_hug", PIP, 5, "BAD KEY!"),
	]
	var expected: Array[HllReputation.Status] = [
		HllReputation.Status.UNKNOWN_TRIGGER,
		HllReputation.Status.UNKNOWN_ACTION,
		HllReputation.Status.BAD_ACTOR,
		HllReputation.Status.STALE_DAY,
		HllReputation.Status.BAD_DAY,
		HllReputation.Status.BAD_DAY,
		HllReputation.Status.BAD_KEY,
	]
	for i in cases.size():
		assert_int(cases[i].status).is_equal(expected[i])
		assert_bool(cases[i].ok()).is_false()
	assert_dict(rep.to_dict()).is_equal(before)
	assert_bool(rep.record(&"group_hug", PIP, 5).ok()).is_true()


func test_at_most_eight_actors() -> void:
	var rep := _fresh()
	for i in HllReputation.MAX_ACTORS:
		assert_bool(rep.record(&"dog_petted", StringName("baby_%d" % i), 1).ok()).is_true()
	var ninth := rep.record(&"dog_petted", &"baby_extra", 1)
	assert_int(ninth.status).is_equal(HllReputation.Status.TOO_MANY_ACTORS)
	assert_bool(rep.record(&"dog_petted", &"baby_0", 1).ok()).is_true()


func test_axes_and_counts_stay_inside_their_limits() -> void:
	var rep := _fresh()
	for day in 400:
		rep.record(&"boss_defeated", PIP, day)
	assert_int(rep.actor_axis(PIP, &"bravery")).is_equal(HllEndingRules.AXIS_LIMIT)
	for day in range(400, 600):
		rep.record(&"dog_blamed", PIP, day)
		rep.record(&"dog_blamed", PIP, day)
	assert_int(rep.actor_axis(PIP, &"kindness")).is_equal(-HllEndingRules.AXIS_LIMIT)


func test_a_closed_reputation_takes_no_reports() -> void:
	var rep := _fresh()
	rep.final = {"ending": "the_blob", "generation": 1, "lines": ["x"]}
	assert_int(rep.record(&"group_hug", PIP, 1).status).is_equal(HllReputation.Status.CLOSED)
	assert_int(rep.recorded).is_equal(0)


func test_a_client_request_is_checked_before_it_is_read() -> void:
	var rep := _fresh()
	var good := {"trigger": "household.hug", "actor": "pip", "day": 2, "key": "net:7"}
	assert_bool(rep.handle_request(good).ok()).is_true()
	var bad_requests: Array = [
		null,
		"household.hug",
		[1, 2],
		{"trigger": "household.hug", "actor": "pip"},
		{"trigger": "household.hug", "actor": "pip", "day": "2"},
		{"trigger": "household.hug", "actor": "pip", "day": 2, "extra": true},
		{"trigger": "HOUSEHOLD.HUG", "actor": "pip", "day": 2},
		{"trigger": "household.hug", "actor": "p" + "i".repeat(80), "day": 2},
		{"trigger": "household.hug", "actor": "pip", "day": 2.5},
	]
	for request: Variant in bad_requests:
		assert_int(rep.handle_request(request).status).is_equal(HllReputation.Status.INVALID)
	assert_int(rep.recorded).is_equal(1)
	assert_int(rep.handle_request(good).status).is_equal(HllReputation.Status.DUPLICATE)


func test_top_action_and_top_axis_break_ties_by_id() -> void:
	var rep := _fresh()
	assert_str(String(rep.top_action(PIP))).is_equal("")
	assert_dict(rep.top_axis(PIP)).is_equal({"axis": &"bravery", "value": 0})
	rep.record(&"hide_and_freeze", PIP, 1)
	rep.record(&"dawn_clean", PIP, 1)
	assert_str(String(rep.top_action(PIP))).is_equal("dawn_clean")
	rep.record(&"dog_blamed", BO, 1)
	rep.record(&"dog_blamed", BO, 1)
	assert_str(String(rep.top_action())).is_equal("dog_blamed")
	assert_dict(rep.top_axis(BO)).is_equal({"axis": &"mischief", "value": 36})
	assert_dict(rep.top_axis(PIP)).is_equal({"axis": &"sneakiness", "value": 35})
