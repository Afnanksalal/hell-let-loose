extends GdUnitTestSuite
## The host's door for rewards and upgrades: shape, sender, phase, rate and duplicate
## request checks, and an end-to-end retry over a hostile fake link.

const NIGHT: StringName = &"night_battle"

var host: HllProgressHost


func before_test() -> void:
	host = HllProgressHost.new(HllCampaignProgress.new())


func _party() -> Array[StringName]:
	return [&"ana", &"bo"]


func _buy(request_id: int, id: String = "wagon_hitch") -> Dictionary:
	return {"request_id": request_id, "kind": "buy_upgrade", "id": id}


func _fund() -> void:
	host.report_outcome(NIGHT, &"won", 1, 1, _party())
	host.report_outcome(NIGHT, &"won", 2, 1, _party())


func _ask(request: Variant, phase: Phase.Id = Phase.Id.DAY, now: int = 0) -> HllProgressResult:
	return host.handle(7, &"ana", request, phase, now, _party())


func test_the_host_pays_an_outcome_once_per_attempt() -> void:
	var first := host.report_outcome(NIGHT, &"won", 4, 1, _party())
	assert_bool(first.ok()).is_true()
	assert_str(first.reward_id).is_equal("g1_d4_night_battle_a1")
	assert_int(host.report_outcome(NIGHT, &"won", 4, 1, _party()).status).is_equal(
		HllProgressResult.Status.DUPLICATE
	)
	assert_bool(host.report_outcome(NIGHT, &"won", 4, 2, _party()).ok()).is_true()


func test_the_generation_is_part_of_the_reward_id() -> void:
	var second := HllProgressHost.new(HllCampaignProgress.new(), 2)
	assert_str(second.report_outcome(NIGHT, &"won", 4, 1, _party()).reward_id).is_equal(
		"g2_d4_night_battle_a1"
	)


func test_bad_days_and_attempts_are_refused() -> void:
	for pair: Array in [[-1, 1], [1, 0], [1, 1000], [HllSaveCodec.MAX_DAY + 1, 1]]:
		(
			assert_int(
				host.report_outcome(NIGHT, &"won", int(pair[0]), int(pair[1]), _party()).status
			)
			. is_equal(HllProgressResult.Status.INVALID)
		)


func test_a_valid_buy_request_spends_and_adds_the_function() -> void:
	_fund()
	var result := _ask(_buy(1))
	assert_bool(result.ok()).is_true()
	assert_bool(host.progress.has_function(&"carry_extra")).is_true()


func test_a_repeated_request_id_returns_the_stored_answer_and_does_not_run_again() -> void:
	_fund()
	_ask(_buy(1))
	var parts := host.progress.balance(&"toy_parts")
	var again := _ask(_buy(1))
	assert_bool(again.duplicate).is_true()
	assert_bool(again.ok()).is_true()
	assert_int(host.progress.balance(&"toy_parts")).is_equal(parts)


func test_a_refused_request_keeps_its_refusal_on_retry_even_after_funds_arrive() -> void:
	var first := _ask(_buy(1))
	assert_int(first.status).is_equal(HllProgressResult.Status.INSUFFICIENT)
	_fund()
	var again := _ask(_buy(1))
	assert_bool(again.duplicate).is_true()
	assert_int(again.status).is_equal(HllProgressResult.Status.INSUFFICIENT)
	assert_bool(_ask(_buy(2)).ok()).is_true()


func test_malformed_requests_are_refused_without_a_trace() -> void:
	var bad: Array[Variant] = [
		null,
		"buy",
		{},
		{"request_id": 1, "kind": "buy_upgrade"},
		{"request_id": 0, "kind": "buy_upgrade", "id": "wagon_hitch"},
		{"request_id": 1.5, "kind": "buy_upgrade", "id": "wagon_hitch"},
		{"request_id": HllProgressHost.MAX_REQUEST_ID + 1, "kind": "buy_upgrade", "id": "x"},
		{"request_id": 1, "kind": "claim_reward", "id": "wagon_hitch"},
		{"request_id": 1, "kind": 4, "id": "wagon_hitch"},
		{"request_id": 1, "kind": "buy_upgrade", "id": "Wagon"},
		{"request_id": 1, "kind": "buy_upgrade", "id": "x".repeat(65)},
		{"request_id": 1, "kind": "buy_upgrade", "id": "wagon_hitch", "extra": 1},
	]
	for request in bad:
		assert_int(_ask(request).status).is_equal(HllProgressResult.Status.INVALID)
	_fund()
	assert_bool(_ask(_buy(1)).ok()).is_true()


func test_a_sender_outside_the_party_and_a_night_request_are_refused() -> void:
	_fund()
	var outsider := host.handle(8, &"mallory", _buy(1), Phase.Id.DAY, 0, _party())
	assert_int(outsider.status).is_equal(HllProgressResult.Status.NOT_OWNER)
	var night := _ask(_buy(2), Phase.Id.NIGHT)
	assert_int(night.status).is_equal(HllProgressResult.Status.WRONG_PHASE)
	assert_bool(host.progress.owns_upgrade(&"wagon_hitch")).is_false()
	assert_bool(_ask(_buy(3), Phase.Id.SUNSET).ok()).is_true()


func test_a_flood_is_rate_limited_and_recovers_with_time() -> void:
	var refused := 0
	for i in 20:
		var result := _ask(_buy(i + 1, "jetpack"), Phase.Id.DAY, 0)
		if result.status == HllProgressResult.Status.RATE_LIMITED:
			refused += 1
	assert_int(refused).is_greater(10)
	_fund()
	assert_bool(_ask(_buy(100), Phase.Id.DAY, 60000).ok()).is_true()


func test_a_reconnect_with_a_new_peer_keeps_the_players_request_memory() -> void:
	_fund()
	host.handle(7, &"ana", _buy(1), Phase.Id.DAY, 0, _party())
	var parts := host.progress.balance(&"toy_parts")
	var after := host.handle(7, &"ana", _buy(1), Phase.Id.DAY, 5000, _party())
	assert_bool(after.duplicate).is_true()
	assert_int(host.progress.balance(&"toy_parts")).is_equal(parts)


func test_requests_over_a_hostile_link_apply_once_each() -> void:
	_fund()
	var clock := HllFakeClock.new()
	var rng := HllTestRng.new(11)
	var wire := HllFakeTransport.new(clock, rng)
	var answers: Array[HllProgressResult] = []
	wire.register(
		1,
		func(from: int, message: Variant) -> void:
			answers.append(
				host.handle(from, &"ana", message, Phase.Id.DAY, clock.now_msec, _party())
			)
	)
	wire.set_default_link(HllFakeTransport.Link.hostile())
	for i in 30:
		wire.send(7, 1, _buy(1))
		clock.advance(40)
	clock.advance_until_idle()
	var paid := answers.filter(
		func(r: HllProgressResult) -> bool: return r.ok() and not r.duplicate
	)
	assert_int(paid.size()).is_equal(1)
	assert_int(host.progress.upgrades.size()).is_equal(1)
	assert_int(host.progress.balance(&"toy_parts")).is_equal(2)
