extends GdUnitTestSuite
## The discovery tree: things open because of what the party did, never because of the
## day, and each discovery says why.

var unlocks: HllUnlocks
var tree: HllDiscoveryTree


func before_test() -> void:
	unlocks = HllUnlocks.new()
	tree = HllDiscoveryTree.from_registry(HllWorldFixtures.registry(), unlocks)
	tree.grant_starting()


func _rule(
	id: StringName, event: StringName, count: int, requires: Array[StringName] = []
) -> HllUnlockRule:
	var rule := HllUnlockRule.new()
	rule.id = id
	rule.category = &"verb"
	rule.display_name = "Thing %s" % id
	rule.event = event
	rule.count = count
	rule.requires = requires
	rule.reason = "the party did it {count} times"
	return rule


func _tiny(rules: Array[HllUnlockRule]) -> HllDiscoveryTree:
	return HllDiscoveryTree.new(unlocks, rules)


func test_starting_unlocks_are_open_with_a_cause() -> void:
	for id in [&"room_nursery", &"room_hall", &"room_kitchen", &"verb_take", &"fight_rhythm"]:
		assert_bool(unlocks.is_unlocked(id)).is_true()
	assert_str(unlocks.cause_of(&"room_hall")).is_equal(HllDiscoveryTree.START_CAUSE)
	assert_bool(unlocks.is_unlocked(&"room_attic")).is_false()


func test_starting_twice_changes_nothing() -> void:
	var before := unlocks.count()
	assert_array(tree.grant_starting().discoveries).is_empty()
	assert_int(unlocks.count()).is_equal(before)


func test_nothing_opens_until_the_count_is_reached() -> void:
	for i in 4:
		assert_array(tree.record(&"climbed", 1).discoveries).is_empty()
	assert_bool(unlocks.is_unlocked(&"room_bathroom")).is_false()
	var outcome := tree.record(&"climbed", 1)
	assert_bool(outcome.ok()).is_true()
	assert_int(outcome.discoveries.size()).is_equal(1)
	assert_str(String(outcome.discoveries[0]["id"])).is_equal("room_bathroom")
	assert_bool(unlocks.is_unlocked(&"room_bathroom")).is_true()


func test_discovery_explains_itself() -> void:
	tree.record(&"climbed", 5)
	var found := unlocks.cause_of(&"room_bathroom")
	assert_str(found).contains("5 climbs")
	var message := tree.message_for(&"room_bathroom", found)
	assert_str(message).starts_with("You discovered The Bathroom because ")
	assert_str(message).contains("5 climbs")


func test_day_alone_opens_nothing() -> void:
	tree.refresh(5000)
	tree.refresh(99999)
	assert_int(unlocks.count()).is_equal(7)
	for id in unlocks.ids():
		assert_str(unlocks.cause_of(id)).is_equal(HllDiscoveryTree.START_CAUSE)


func test_prerequisites_hold_a_rule_back_until_they_open() -> void:
	tree.record(&"hid", 6)
	assert_bool(unlocks.is_unlocked(&"room_basement")).is_true()
	tree.record(&"reached_window", 3)
	assert_bool(unlocks.is_unlocked(&"room_attic")).is_true()

	var fresh := HllUnlocks.new()
	var other := HllDiscoveryTree.from_registry(HllWorldFixtures.registry(), fresh)
	other.grant_starting()
	other.record(&"reached_window", 3)
	assert_bool(fresh.is_unlocked(&"room_attic")).is_false()
	other.record(&"hid", 6)
	assert_bool(fresh.is_unlocked(&"room_basement")).is_true()
	# The window count was already met, so the attic opens in the same step.
	assert_bool(fresh.is_unlocked(&"room_attic")).is_true()


func test_one_event_can_open_a_chain_in_order() -> void:
	var rules: Array[HllUnlockRule] = [
		_rule(&"verb_c", &"poke", 3, [&"verb_b"]),
		_rule(&"verb_b", &"poke", 2, [&"verb_a"]),
		_rule(&"verb_a", &"poke", 1),
	]
	unlocks = HllUnlocks.new()
	var small := _tiny(rules)
	var outcome := small.record(&"poke", 3)
	assert_int(outcome.discoveries.size()).is_equal(3)
	assert_array(unlocks.in_order()).is_equal([&"verb_a", &"verb_b", &"verb_c"])


func test_unknown_or_malformed_events_are_refused_and_change_nothing() -> void:
	var before := tree.to_dict()
	for event in [&"no_such_event", &"", &"Climbed", &"climbed!"]:
		var outcome := tree.record(event, 1)
		assert_bool(outcome.ok()).is_false()
		assert_array(outcome.discoveries).is_empty()
	assert_dict(tree.to_dict()).is_equal(before)


func test_amounts_outside_the_range_are_refused() -> void:
	for amount in [0, -1, HllDiscoveryTree.MAX_STEP + 1, 1000000]:
		assert_bool(tree.record(&"climbed", amount).ok()).is_false()
	assert_int(int(tree.counters.get(&"climbed", 0))).is_equal(0)
	assert_bool(tree.record(&"climbed", HllDiscoveryTree.MAX_STEP).ok()).is_true()


func test_counters_stop_at_the_cap() -> void:
	tree.counters[&"climbed"] = HllDiscoveryTree.MAX_COUNT - 2
	tree.record(&"climbed", 10)
	assert_int(int(tree.counters[&"climbed"])).is_equal(HllDiscoveryTree.MAX_COUNT)


func test_progress_reports_what_is_missing() -> void:
	tree.record(&"hid", 2)
	var info := tree.progress(&"boss_vacuum")
	assert_bool(info["known"]).is_true()
	assert_bool(info["open"]).is_false()
	assert_int(info["have"]).is_equal(2)
	assert_int(info["need"]).is_equal(4)
	assert_array(info["missing"]).is_empty()
	var attic := tree.progress(&"room_attic")
	assert_array(attic["missing"]).is_equal([&"room_basement"])
	assert_bool(tree.progress(&"nothing_here")["known"]).is_false()


func test_every_non_starting_rule_can_be_reached() -> void:
	# Feed every event often enough, in rounds, until nothing new opens.
	var rounds := 0
	var last := -1
	while unlocks.count() != last and rounds < 50:
		last = unlocks.count()
		for event in tree.events():
			tree.record(event, HllDiscoveryTree.MAX_STEP)
		rounds += 1
	var registry := HllWorldFixtures.registry()
	for id in registry.ids(HllWorldContent.KIND_UNLOCK):
		(
			assert_bool(unlocks.is_unlocked(id))
			. override_failure_message("never opens: %s" % id)
			. is_true()
		)


func test_counters_round_trip_and_unknown_events_are_dropped() -> void:
	tree.record(&"climbed", 3)
	var data := HllWorldFixtures.through_save_text(tree.to_dict())
	data["retired_event"] = 4
	var other := HllDiscoveryTree.from_registry(HllWorldFixtures.registry(), HllUnlocks.new())
	assert_str(other.load_dict(data)).is_empty()
	assert_int(int(other.counters[&"climbed"])).is_equal(3)
	assert_bool(other.counters.has(&"retired_event")).is_false()


func test_bad_counters_are_refused() -> void:
	tree.record(&"climbed", 3)
	for data: Variant in [null, [], {"climbed": -1}, {"climbed": "many"}, {"climbed": 1.5}]:
		assert_str(tree.load_dict(data)).is_not_empty()
		assert_int(int(tree.counters[&"climbed"])).is_equal(3)


func test_seeded_play_always_ends_consistent() -> void:
	# Random reports over many sessions: every open unlock has its requirements open
	# and its counter reached, and the order numbers stay unique.
	var events := tree.events()
	for seed_value in range(1, 31):
		var rng := HllTestRng.new(seed_value)
		var local := HllUnlocks.new()
		var local_tree := HllDiscoveryTree.from_registry(HllWorldFixtures.registry(), local)
		local_tree.grant_starting()
		for _step in 150:
			local_tree.record(rng.pick(events), rng.int_in(1, 4), rng.int_in(0, 50))
		var seen: Dictionary = {}
		for id in local.ids():
			var rule := local_tree.rule(id)
			assert_object(rule).is_not_null()
			for need in rule.requires:
				assert_bool(local.is_unlocked(need)).is_true()
			if not rule.starting:
				assert_int(int(local_tree.counters.get(rule.event, 0))).is_greater_equal(rule.count)
		for id in local.in_order():
			assert_bool(seen.has(id)).is_false()
			seen[id] = true
