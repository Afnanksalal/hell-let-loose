extends GdUnitTestSuite
## The host's guards on their own: rate limit, request memory, roster, action router.

# ---------------------------------------------------------------- rate limiter


func test_a_burst_up_to_capacity_passes_and_the_next_request_is_refused() -> void:
	var limiter := HllRateLimiter.new(5.0, 1.0)
	for i in 5:
		assert_bool(limiter.allow(7, 0)).is_true()
	assert_bool(limiter.allow(7, 0)).is_false()
	assert_int(limiter.refused(7)).is_equal(1)


func test_tokens_come_back_with_time_but_never_beyond_capacity() -> void:
	var limiter := HllRateLimiter.new(3.0, 2.0)
	for i in 3:
		limiter.allow(1, 0)
	assert_bool(limiter.allow(1, 400)).is_false()
	assert_bool(limiter.allow(1, 1000)).is_true()
	assert_bool(limiter.allow(1, 1000)).is_true()
	assert_bool(limiter.allow(1, 1000)).is_false()
	for i in 3:
		assert_bool(limiter.allow(1, 100000)).is_true()
	assert_bool(limiter.allow(1, 100000)).is_false()


func test_each_key_has_its_own_bucket_and_a_clock_that_goes_back_earns_nothing() -> void:
	var limiter := HllRateLimiter.new(1.0, 100.0)
	assert_bool(limiter.allow(1, 1000)).is_true()
	assert_bool(limiter.allow(2, 1000)).is_true()
	assert_bool(limiter.allow(1, 500)).is_false()
	limiter.forget(1)
	assert_bool(limiter.allow(1, 500)).is_true()
	limiter.calm(2)
	assert_int(limiter.refused(2)).is_equal(0)


func test_cost_and_degenerate_settings_are_handled() -> void:
	var limiter := HllRateLimiter.new(-5.0, -1.0)
	assert_float(limiter.capacity).is_equal(1.0)
	assert_bool(limiter.allow(1, 0, 2.0)).is_false()
	assert_bool(limiter.allow(1, 0, 1.0)).is_true()
	assert_bool(limiter.allow(1, 10000, 1.0)).is_false()


# ---------------------------------------------------------------- request book


func test_a_remembered_request_answers_with_the_first_verdict_flagged_as_a_duplicate() -> void:
	var book := HllRequestBook.new(4)
	assert_bool(book.recall(2, 10).is_empty()).is_true()
	book.remember(2, 10, {"ok": true, "reason": "", "kind": "x", "duplicate": false})
	var again: Dictionary = book.recall(2, 10)
	assert_bool(again["ok"]).is_true()
	assert_bool(again["duplicate"]).is_true()
	assert_bool(book.recall(3, 10).is_empty()).is_true()


func test_an_evicted_request_id_can_never_run_again() -> void:
	var book := HllRequestBook.new(3)
	for id in [1, 2, 3, 4]:
		book.remember(5, id, {"ok": true, "reason": "", "kind": "x"})
	var old: Dictionary = book.recall(5, 1)
	assert_bool(old["ok"]).is_false()
	assert_str(old["reason"]).is_equal("stale request id")
	assert_bool(book.recall(5, 5).is_empty()).is_true()


func test_ids_that_are_not_positive_are_never_remembered() -> void:
	var book := HllRequestBook.new(3)
	book.remember(1, 0, {"ok": true})
	book.remember(1, -4, {"ok": true})
	book.remember(0, 4, {"ok": true})
	assert_bool(book.recall(1, 0).is_empty()).is_true()
	assert_bool(book.recall(0, 4).is_empty()).is_true()
	book.remember(1, 8, {"ok": true, "reason": "", "kind": ""})
	book.forget(1)
	assert_bool(book.recall(1, 8).is_empty()).is_true()


# ---------------------------------------------------------------- roster


func test_pids_are_stable_and_the_host_is_pid_one() -> void:
	var roster := HllRoster.new()
	var look := HllLook.default_look().with_color(HllLookColors.ROLE_CLOTHING, 1)
	assert_int(roster.add(1, "Host", look, "")).is_equal(1)
	var kid: int = roster.add(55, "Kid", look, "t1")
	assert_int(kid).is_equal(2)
	assert_int(roster.add(56, "Other", look, "t2")).is_equal(3)
	assert_int(roster.peer_of(kid)).is_equal(55)
	assert_str(roster.name_of(kid)).is_equal("Kid")
	assert_array(roster.ids()).is_equal([1, 2, 3])


func test_an_away_player_is_found_by_token_and_takes_the_slot_back() -> void:
	var roster := HllRoster.new()
	var look := HllLook.default_look()
	roster.add(1, "Host", look, "")
	var kid: int = roster.add(55, "Kid", look, "tok")
	assert_int(roster.pid_for_token("tok")).is_equal(0)
	roster.detach(kid, 1000)
	assert_int(roster.peer_of(kid)).is_equal(0)
	assert_array(roster.away_ids()).is_equal([kid])
	assert_int(roster.pid_for_token("tok")).is_equal(kid)
	assert_int(roster.pid_for_token("wrong")).is_equal(0)
	assert_int(roster.pid_for_token("")).is_equal(0)
	roster.rebind(kid, 90)
	assert_int(roster.peer_of(kid)).is_equal(90)
	assert_array(roster.away_ids()).is_empty()


func test_a_player_away_past_the_grace_period_is_expired_and_the_host_never_is() -> void:
	var roster := HllRoster.new()
	var look := HllLook.default_look()
	roster.add(1, "Host", look, "")
	var kid: int = roster.add(9, "Kid", look, "t")
	roster.detach(kid, 100)
	assert_array(roster.expired(5099, 5000)).is_empty()
	assert_array(roster.expired(5100, 5000)).is_equal([kid])
	assert_bool(roster.forfeit(kid)).is_true()
	assert_bool(roster.forfeit(kid)).is_false()
	assert_bool(roster.forfeit(HllRoster.HOST_PID)).is_false()
	assert_bool(roster.has(HllRoster.HOST_PID)).is_true()


# ---------------------------------------------------------------- action router


func _router(spec: HllActionSpec) -> HllActionRouter:
	var router := HllActionRouter.new()
	(
		assert_str(
			router.register(&"do_it", spec, func(_s: int, _p: Dictionary) -> bool: return true)
		)
		. is_empty()
	)
	return router


func test_registration_refuses_a_bad_kind_or_handler() -> void:
	var router := HllActionRouter.new()
	var handler := func(_s: int, _p: Dictionary) -> bool: return true
	assert_str(router.register(&"Bad Kind", HllActionSpec.plain(), handler)).is_not_empty()
	assert_str(router.register(&"ok_kind", HllActionSpec.plain(), Callable())).is_not_empty()
	assert_bool(router.has(&"ok_kind")).is_false()


func test_the_router_refuses_malformed_unknown_and_oversized_requests() -> void:
	var router := _router(HllActionSpec.plain())
	assert_str(router.refusal(&"", {}, 2, 2, 0, 0)).is_equal("malformed request")
	assert_str(router.refusal(&"do_it", 5, 2, 2, 0, 0)).is_equal("malformed request")
	assert_str(router.refusal(&"nope", {}, 2, 2, 0, 0)).is_equal("unknown action")
	var big: Dictionary = {}
	for i in HllNet.MAX_PAYLOAD_KEYS + 1:
		big["k%d" % i] = i
	assert_str(router.refusal(&"do_it", big, 2, 2, 0, 0)).is_equal("payload too large")
	assert_str(router.refusal(&"do_it", {"a": 1}, 2, 2, 0, 0)).is_empty()


func test_a_schema_refuses_wrong_types_ranges_and_extra_fields() -> void:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["n"],
				"fields":
				{"n": {"type": "int", "min": 0, "max": 10}, "s": {"type": "string", "max": 4}},
			}
		)
	)
	var router := _router(spec)
	assert_str(router.refusal(&"do_it", {"n": 3}, 2, 2, 0, 0)).is_empty()
	for bad: Dictionary in [
		{}, {"n": 11}, {"n": -1}, {"n": "3"}, {"n": 3, "z": 1}, {"n": 3, "s": "toolong"}, {"n": NAN}
	]:
		assert_str(router.refusal(&"do_it", bad, 2, 2, 0, 0)).starts_with("bad payload")


func test_the_payload_byte_limit_applies_even_when_the_schema_allows_it() -> void:
	var spec := HllActionSpec.with_schema(
		{"type": "dict", "values": {"type": "value", "max_string": 100000}}
	)
	var router := _router(spec)
	var payload: Dictionary = {"a": "x".repeat(HllNetCodec.MAX_PAYLOAD_BYTES + 10)}
	assert_str(router.refusal(&"do_it", payload, 2, 2, 0, 0)).is_equal(
		"bad payload: payload too large"
	)


func test_host_only_phase_and_running_rules() -> void:
	var spec := HllActionSpec.plain()
	spec.host_only = true
	var router := _router(spec)
	assert_str(router.refusal(&"do_it", {}, 2, 2, 0, 0)).is_equal("only the host may do this")
	assert_str(router.refusal(&"do_it", {}, HllNet.HOST_ID, 1, 0, 0)).is_empty()
	var phased := HllActionSpec.plain()
	phased.require_running = true
	phased.phases = [Phase.Id.NIGHT]
	router = _router(phased)
	assert_str(router.refusal(&"do_it", {}, 2, 2, -1, 0)).is_equal("no game is running")
	assert_str(router.refusal(&"do_it", {}, 2, 2, Phase.Id.DAY, 0)).is_equal(
		"not allowed in this phase"
	)
	assert_str(router.refusal(&"do_it", {}, 2, 2, Phase.Id.NIGHT, 0)).is_empty()


func test_ownership_is_checked_against_the_sender_not_the_payload() -> void:
	var spec := HllActionSpec.plain()
	spec.owner_field = "seat"
	spec.owner_check = func(pid: int, value: Variant) -> bool: return value == "seat_%d" % pid
	var router := _router(spec)
	assert_str(router.refusal(&"do_it", {"seat": "seat_2"}, 7, 2, 0, 0)).is_empty()
	assert_str(router.refusal(&"do_it", {"seat": "seat_3"}, 7, 2, 0, 0)).is_equal(
		"not yours to act for"
	)
	assert_str(router.refusal(&"do_it", {}, 7, 2, 0, 0)).starts_with("bad payload")
	spec.owner_check = Callable()
	assert_str(router.refusal(&"do_it", {"seat": "seat_2"}, 7, 2, 0, 0)).is_equal(
		"not yours to act for"
	)


func test_a_minimum_interval_applies_per_player_and_per_kind() -> void:
	var spec := HllActionSpec.plain()
	spec.min_interval_msec = 500
	var router := _router(spec)
	assert_str(router.refusal(&"do_it", {}, 7, 2, 0, 1000)).is_empty()
	router.note_accepted(2, &"do_it", 1000)
	assert_str(router.refusal(&"do_it", {}, 7, 2, 0, 1200)).is_equal("too soon after the last one")
	assert_str(router.refusal(&"do_it", {}, 8, 3, 0, 1200)).is_empty()
	assert_str(router.refusal(&"do_it", {}, 7, 2, 0, 1500)).is_empty()
	router.forget(2)
	assert_str(router.refusal(&"do_it", {}, 7, 2, 0, 1200)).is_empty()
