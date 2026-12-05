extends GdUnitTestSuite
## The host front door: request shape, phase, rate, duplicate ids and refusals (D148).

const SEED: int = 8401


func _host(seed_value: int = 1) -> HllItemHost:
	var fixture := HllItemFixture.make(seed_value)
	fixture.stock(3)
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 40
	return HllItemHost.new(fixture.section, progress, fixture.generator)


func _craft_request(id: int) -> Dictionary:
	return {
		"request_id": id, "kind": "craft", "verb": "tie", "ingredients": ["sock", "rubber_band"]
	}


func test_a_craft_request_runs_on_the_host() -> void:
	var host := _host()
	var result := host.handle(1, _craft_request(1), Phase.Id.DAY, 0, 1)
	assert_bool(result.ok()).is_true()
	assert_int(result.outcome).is_equal(HllItemResult.Outcome.CRAFTED)
	assert_int(host.section.items.size()).is_equal(1)


func test_a_repeated_request_id_gets_the_stored_verdict_and_changes_nothing() -> void:
	var host := _host(2)
	host.handle(1, _craft_request(5), Phase.Id.DAY, 0, 1)
	var after_one := host.section.to_dict()
	var again := host.handle(1, _craft_request(5), Phase.Id.DAY, 10, 1)
	assert_bool(again.duplicate).is_true()
	assert_int(again.outcome).is_equal(HllItemResult.Outcome.CRAFTED)
	assert_dict(host.section.to_dict()).is_equal(after_one)
	var other_player := host.handle(2, _craft_request(5), Phase.Id.DAY, 20, 1)
	assert_bool(other_player.duplicate).is_false()


func test_the_verdict_survives_a_reconnect_because_it_is_keyed_by_player() -> void:
	var host := _host(3)
	host.handle(7, {"request_id": 1, "kind": "open_crate"}, Phase.Id.DAY, 0, 2)
	var again := host.handle(7, {"request_id": 1, "kind": "open_crate"}, Phase.Id.DAY, 5000, 2)
	assert_bool(again.duplicate).is_true()
	assert_int(host.section.items.size()).is_equal(1)
	assert_int(host.progress.balance(&"toy_parts")).is_equal(36)


func test_requests_are_refused_outside_day_and_sunset() -> void:
	var host := _host(4)
	var before := host.section.to_dict()
	for phase in [Phase.Id.NIGHT, Phase.Id.DAWN, Phase.Id.RESULT]:
		var result := host.handle(1, _craft_request(int(phase) + 1), phase, 0, 1)
		assert_int(result.status).is_equal(HllItemResult.Status.WRONG_PHASE)
	assert_dict(host.section.to_dict()).is_equal(before)
	assert_bool(host.handle(1, _craft_request(9), Phase.Id.SUNSET, 0, 1).ok()).is_true()


func test_malformed_requests_are_refused() -> void:
	var host := _host(5)
	var before := host.section.to_dict()
	var bad: Array = [
		null,
		"craft",
		[],
		{},
		{"request_id": 1},
		{"request_id": 0, "kind": "open_crate"},
		{"request_id": -3, "kind": "open_crate"},
		{"request_id": 1.5, "kind": "open_crate"},
		{"request_id": 3000000000, "kind": "open_crate"},
		{"request_id": 1, "kind": "open_crate", "extra": 1},
		{"request_id": 1, "kind": "report_reward"},
		{"request_id": 1, "kind": 7},
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": []},
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": ["a", "b", "c", "d", "e"]},
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": [1, 2]},
		{"request_id": 1, "kind": "craft", "verb": "Tie Up", "ingredients": ["sock", "kazoo"]},
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": "sock"},
		{"request_id": 1, "kind": "craft", "verb": "tie", "ingredients": ["sock", "../etc"]},
		{
			"request_id": 1,
			"kind": "craft",
			"verb": "x".repeat(100),
			"ingredients": ["sock", "kazoo"]
		},
		{"request_id": 1, "kind": "discard", "uid": "not a uid"},
		{"request_id": 1, "kind": "discard"},
	]
	for request: Variant in bad:
		var result := host.handle(1, request, Phase.Id.DAY, 0, 1)
		assert_int(result.status).override_failure_message("accepted %s" % str(request)).is_equal(
			HllItemResult.Status.INVALID
		)
	assert_dict(host.section.to_dict()).is_equal(before)


func test_a_flood_is_rate_limited() -> void:
	var host := _host(6)
	var refused := 0
	for i in 30:
		var result := host.handle(1, _craft_request(i + 1), Phase.Id.DAY, 0, 1)
		if result.status == HllItemResult.Status.RATE_LIMITED:
			refused += 1
	assert_int(refused).is_greater(15)
	(
		assert_bool(
			(
				host.handle(1, _craft_request(99), Phase.Id.DAY, 60000, 1).status
				!= HllItemResult.Status.RATE_LIMITED
			)
		)
		. is_true()
	)


func test_discard_removes_an_item_but_never_an_heirloom() -> void:
	var host := _host(7)
	var fixture_items := HllItemFixture.make(7)
	fixture_items.section = host.section
	fixture_items.novelty = HllItemNovelty.new(host.section.seen)
	fixture_items.generator = HllItemGenerator.new(
		fixture_items.catalog, fixture_items.unlocks, fixture_items.novelty
	)
	var gear := fixture_items.roll(&"gear", 3, 1)[0]
	var removed := host.handle(
		1, {"request_id": 1, "kind": "discard", "uid": gear.uid}, Phase.Id.DAY, 0, 3
	)
	assert_bool(removed.ok()).is_true()
	assert_int(removed.outcome).is_equal(HllItemResult.Outcome.DISCARDED)
	assert_bool(host.section.has_item(gear.uid)).is_false()
	var missing := host.handle(
		1, {"request_id": 2, "kind": "discard", "uid": gear.uid}, Phase.Id.DAY, 0, 3
	)
	assert_int(missing.status).is_equal(HllItemResult.Status.UNKNOWN_ITEM)
	fixture_items.roll(&"cosmetic", 3, 2)
	var next := host.section.next_generation()
	var heir_host := HllItemHost.new(next, host.progress, fixture_items.generator)
	var heirloom_uid := next.items[0].uid
	var kept := heir_host.handle(
		1, {"request_id": 1, "kind": "discard", "uid": heirloom_uid}, Phase.Id.DAY, 0, 3
	)
	assert_int(kept.status).is_equal(HllItemResult.Status.LOCKED)
	assert_bool(next.has_item(heirloom_uid)).is_true()


func test_a_crate_request_without_toy_parts_is_refused() -> void:
	var host := _host(8)
	host.progress.balances[&"toy_parts"] = 0
	var result := host.handle(1, {"request_id": 1, "kind": "open_crate"}, Phase.Id.DAY, 0, 2)
	assert_int(result.status).is_equal(HllItemResult.Status.INSUFFICIENT)


func test_report_reward_goes_through_the_grants() -> void:
	var host := _host(9)
	var paid := host.progress.award(
		HllProgressData.make_reward_id(1, 1, &"night_battle", 1),
		&"night_battle",
		&"won",
		[&"ana"] as Array[StringName]
	)
	assert_bool(host.report_reward(paid, &"won", 1).ok()).is_true()
	assert_int(host.report_reward(paid, &"won", 1).status).is_equal(HllItemResult.Status.DUPLICATE)


func test_fuzzed_requests_never_break_the_section() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(SEED))
	var host := _host(10)
	for i in HllFuzz.env_iterations(300):
		var request: Variant = HllFuzz.random_variant(rng)
		if rng.chance(0.5):
			request = HllFuzz.mutate_variant(rng, _craft_request(rng.int_in(1, 50)), 0.3)
		host.handle(
			rng.int_in(1, 3),
			request,
			rng.pick([Phase.Id.DAY, Phase.Id.NIGHT]),
			i * 2000,
			rng.int_in(-1, 5)
		)
		assert_str(HllItemSection.problem_with(host.section.to_dict())).is_empty()
