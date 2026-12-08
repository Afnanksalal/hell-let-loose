extends GdUnitTestSuite
## State replication over the fake transport: delay, drop, duplicate, reorder, partition,
## damaged state and damaged messages. The host and client classes are the production
## ones; only the wire is fake, so every run with the same seed is identical.

const HOST: int = 1
const CLIENT: int = 2
const DOMAIN: StringName = &"flags"

var _clock: HllFakeClock
var _wire: HllFakeTransport
var _host: HllReplicaHost
var _client: HllReplicaClient
var _flags: Dictionary = {}


func _build(seed_value: int, link: HllFakeTransport.Link = null) -> void:
	_clock = HllFakeClock.new()
	_wire = HllFakeTransport.new(_clock, HllTestRng.new(seed_value))
	if link != null:
		_wire.set_default_link(link)
	_flags = {}
	var now := func() -> int: return _clock.now_msec
	_host = HllReplicaHost.new(
		77, func(_peer: int, message: Dictionary) -> void: _wire.send(HOST, CLIENT, message), now
	)
	_client = HllReplicaClient.new(
		func(message: Dictionary) -> void: _wire.send(CLIENT, HOST, message), now
	)
	_client.declare(DOMAIN, func(data: Dictionary) -> String: return _check_flags(data))
	_host.add_domain(DOMAIN, func() -> Dictionary: return _flags)
	_wire.register(CLIENT, func(_from: int, message: Variant) -> void: _client.receive(message))
	_wire.register(HOST, func(from: int, message: Variant) -> void: _host.handle(from, message))


func _check_flags(data: Dictionary) -> String:
	return HllSchema.validate(data, HllNetCodec.flags_spec())


## Runs the host and client loops for `msec` of fake time in 10 ms steps.
func _run(msec: int) -> void:
	for _i in int(msec / 10.0):
		_clock.advance(10)
		_host.tick()
		_client.tick()


func _change(key: String, value: Variant) -> void:
	_flags[key] = value
	_host.refresh()


func _in_sync() -> bool:
	return (
		_client.digest_of(DOMAIN) == HllNetCodec.digest(HllNetCodec.plain(_flags))
		and _client.data(DOMAIN) == HllNetCodec.plain(_flags)
	)


func test_a_client_that_joins_gets_everything_and_then_follows_changes() -> void:
	_build(1)
	_flags = {"lamp": true, "cookies": 3}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(50)
	assert_bool(_in_sync()).is_true()
	assert_bool(_client.is_synced()).is_true()
	_change("cookies", 4)
	_change("door", "open")
	_run(50)
	assert_bool(_in_sync()).is_true()
	assert_int(_client.applied_deltas).is_greater(0)


func test_a_key_the_host_removes_is_removed_on_the_client() -> void:
	_build(2)
	_flags = {"a": 1, "b": 2}
	_host.sync_peer(CLIENT)
	_run(30)
	_flags.erase("a")
	_host.refresh()
	_run(30)
	assert_bool(_client.data(DOMAIN).has("a")).is_false()
	assert_bool(_in_sync()).is_true()


func test_a_delay_changes_when_the_client_sees_a_change_not_what_it_sees() -> void:
	_build(3, HllFakeTransport.Link.delayed(120, 40))
	_host.sync_peer(CLIENT)
	_run(300)
	_change("cookies", 9)
	_run(60)
	assert_bool(_client.data(DOMAIN).has("cookies")).is_false()
	_run(300)
	assert_bool(_in_sync()).is_true()
	assert_int(_client.divergence_log.size()).is_equal(0)


func test_a_dropped_delta_is_noticed_from_the_next_one_and_healed_by_a_resync() -> void:
	_build(4)
	_host.sync_peer(CLIENT)
	_run(30)
	_wire.drop_next(HOST, CLIENT, 1)
	_change("a", 1)
	_change("b", 2)
	_run(100)
	assert_bool(_client.data(DOMAIN).has("b")).is_false()
	_run(HllReplicaClient.GAP_TIMEOUT_MSEC + 200)
	assert_bool(_in_sync()).is_true()
	assert_int(_client.resyncs_requested).is_greater(0)
	assert_int(_host.resyncs_served).is_greater(0)


func test_a_dropped_last_delta_is_found_by_the_next_beat() -> void:
	_build(5)
	_host.sync_peer(CLIENT)
	_run(30)
	_wire.drop_next(HOST, CLIENT, 1)
	_change("only", 1)
	_run(100)
	assert_bool(_in_sync()).is_false()
	_run(HllReplicaHost.BEAT_INTERVAL_MSEC + HllReplicaClient.GAP_TIMEOUT_MSEC + 400)
	assert_bool(_in_sync()).is_true()


func test_duplicated_deltas_are_applied_once() -> void:
	var link := HllFakeTransport.Link.new()
	link.duplicate_rate = 1.0
	_build(6, link)
	_host.sync_peer(CLIENT)
	for i in 10:
		_change("k%d" % i, i)
	_run(200)
	assert_bool(_in_sync()).is_true()
	assert_int(_client.duplicates).is_greater(0)
	assert_int(_client.applied_deltas).is_less_equal(10)


func test_reordered_deltas_wait_for_the_missing_one_and_apply_in_order() -> void:
	_build(7)
	_host.sync_peer(CLIENT)
	_run(30)
	_host.add_domain(&"extra", func() -> Dictionary: return {})
	var link := HllFakeTransport.Link.new()
	link.reorder_rate = 1.0
	link.reorder_extra_msec = 80
	_wire.set_default_link(link)
	for i in 6:
		_change("k%d" % i, i)
	_run(HllReplicaClient.GAP_TIMEOUT_MSEC + 600)
	assert_bool(_in_sync()).is_true()


func test_a_partition_heals_by_itself_when_the_link_returns() -> void:
	_build(8)
	_host.sync_peer(CLIENT)
	_run(30)
	_wire.set_partitioned(HOST, CLIENT, true)
	for i in 5:
		_change("p%d" % i, i)
		_run(300)
	assert_bool(_in_sync()).is_false()
	_wire.set_partitioned(HOST, CLIENT, false)
	_run(HllReplicaHost.BEAT_INTERVAL_MSEC * 2 + HllReplicaClient.GAP_TIMEOUT_MSEC + 1500)
	assert_bool(_in_sync()).is_true()


func test_a_hostile_link_still_converges_for_several_seeds() -> void:
	for seed_value in [11, 12, 13, 14, 15]:
		_build(seed_value, HllFakeTransport.Link.hostile(30))
		var rng := HllTestRng.new(seed_value * 7)
		_host.sync_peer(CLIENT)
		for step in 40:
			var key := "k%d" % rng.int_in(0, 12)
			if rng.chance(0.2):
				_flags.erase(key)
				_host.refresh()
			else:
				_change(key, rng.int_in(0, 99))
			_run(rng.int_in(10, 120))
		# The link stays hostile; the beat and the resync must still bring it home.
		_run(30000)
		(
			assert_bool(_in_sync())
			. override_failure_message("seed %d did not converge" % seed_value)
			. is_true()
		)


func test_state_damaged_on_the_client_is_detected_recorded_and_healed() -> void:
	_build(9)
	_flags = {"cookies": 1, "lamp": true}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	_client.data(DOMAIN)["lamp"] = false
	assert_bool(_in_sync()).is_false()
	# The client keeps the digest the host sent, so only the next change shows the damage:
	# it builds on the damaged data and its digest does not match.
	_change("cookies", 2)
	_run(HllReplicaClient.RESYNC_RETRY_MSEC + 200)
	assert_bool(_in_sync()).is_true()
	assert_int(_client.divergence_log.size()).is_greater(0)
	assert_str(String(_client.divergence_log[0]["kind"])).is_equal("delta_digest")
	assert_int(int(_client.divergence_log[0]["recovered_at"])).is_greater(-1)


func test_a_client_whose_digest_differs_at_the_same_revision_asks_for_a_copy() -> void:
	_build(10)
	_flags = {"cookies": 1}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	_client._domains[DOMAIN]["dg"] = "bad"
	_run(HllReplicaHost.BEAT_INTERVAL_MSEC + 400)
	assert_bool(_in_sync()).is_true()
	assert_str(String(_client.divergence_log[0]["kind"])).is_equal("state_mismatch")


func test_a_message_that_fails_its_schema_changes_nothing() -> void:
	_build(12)
	_flags = {"a": 1}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	var before: String = var_to_str(_client.data(DOMAIN))
	var bad: Array = [
		null,
		5,
		"text",
		[],
		{},
		{"k": "delta"},
		{"k": "delta", "e": 77, "d": "flags", "base": 1, "rev": 2, "set": 5, "del": [], "dg": "x"},
		{
			"k": "full",
			"e": 77,
			"all": true,
			"domains": {"flags": {"rev": 9, "data": {"a": 1}, "dg": "no"}}
		},
		{"k": "beat", "e": 77, "revs": {"flags": "x"}, "dgs": {}},
		{"k": "resync", "e": 77, "domains": []},
	]
	for message: Variant in bad:
		assert_str(_client.receive(message)).is_not_empty()
	assert_str(var_to_str(_client.data(DOMAIN))).is_equal(before)
	assert_int(_client.refused_count).is_equal(bad.size())


func test_a_delta_that_breaks_the_domain_rules_is_refused_and_state_stays() -> void:
	_build(13)
	_flags = {"a": 1}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	var key_too_long := "k".repeat(200)
	var data: Dictionary = _client.data(DOMAIN).duplicate()
	data[key_too_long] = 1
	var message := {
		"k": "delta",
		"e": 77,
		"d": "flags",
		"base": _client.rev(DOMAIN),
		"rev": _client.rev(DOMAIN) + 1,
		"set": {key_too_long: 1},
		"del": [],
		"dg": HllNetCodec.digest(data),
	}
	assert_str(_client.receive(message)).is_not_empty()
	assert_bool(_client.data(DOMAIN).has(key_too_long)).is_false()


func test_random_garbage_is_refused_without_changing_state() -> void:
	_build(14)
	_flags = {"a": 1, "b": [1, 2]}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	var before: String = var_to_str(_client.data(DOMAIN))
	var rng := HllTestRng.new(99)
	for i in 400:
		_client.receive(HllFuzz.random_variant(rng, 4))
		_client.receive(
			HllFuzz.mutate_variant(
				rng, {"k": "beat", "e": 77, "revs": {"flags": 1}, "dgs": {}}, 0.4
			)
		)
	assert_str(var_to_str(_client.data(DOMAIN))).is_equal(before)
	assert_bool(_client.is_synced()).is_true()


func test_a_resync_request_from_a_client_is_checked_by_the_host() -> void:
	_build(15)
	_flags = {"a": 1}
	_host.refresh()
	assert_str(_host.handle(CLIENT, 5)).is_not_empty()
	assert_str(_host.handle(CLIENT, {"k": "resync", "e": 1, "domains": ["nope"]})).is_not_empty()
	assert_str(_host.handle(CLIENT, {"k": "full", "e": 1, "domains": []})).is_not_empty()
	assert_int(_host.resyncs_refused).is_equal(3)
	assert_str(_host.handle(CLIENT, {"k": "resync", "e": 1, "domains": []})).is_empty()
	_run(30)
	assert_bool(_in_sync()).is_true()


func test_a_new_host_epoch_replaces_what_the_client_held() -> void:
	_build(16)
	_flags = {"old": 1}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	var other_flags: Dictionary = {"fresh": 2}
	var other := HllReplicaHost.new(
		78,
		func(_peer: int, message: Dictionary) -> void: _wire.send(HOST, CLIENT, message),
		func() -> int: return _clock.now_msec
	)
	other.add_domain(DOMAIN, func() -> Dictionary: return other_flags)
	other.sync_peer(CLIENT)
	_run(30)
	assert_int(_client.epoch).is_equal(78)
	assert_bool(_client.data(DOMAIN).has("old")).is_false()
	assert_int(int(_client.data(DOMAIN)["fresh"])).is_equal(2)
	# A late message from the old host is stale and ignored.
	_flags["late"] = 1
	_host.refresh()
	_run(30)
	assert_bool(_client.data(DOMAIN).has("late")).is_false()
	assert_int(_client.stale).is_greater(0)


func test_an_undeclared_domain_is_never_accepted() -> void:
	_build(17)
	_host.add_domain(&"secret", func() -> Dictionary: return {"x": 1})
	_host.sync_peer(CLIENT)
	_run(50)
	assert_bool(_client.has_domain(&"secret")).is_false()
	assert_int(_client.unknown_domains).is_greater(0)
	# The domains it did declare still arrive.
	_flags = {"a": 1}
	_host.refresh()
	_run(100)
	assert_bool(_in_sync()).is_true()


func test_the_host_sends_a_full_copy_when_most_of_a_domain_changed() -> void:
	_build(18)
	_flags = {"a": 1, "b": 2, "c": 3, "d": 4}
	_host.refresh()
	_host.sync_peer(CLIENT)
	_run(30)
	var fulls: int = _host.fulls_sent
	_flags = {"a": 9, "b": 9, "c": 9, "d": 4}
	_host.refresh()
	_run(30)
	assert_int(_host.fulls_sent).is_greater(fulls)
	assert_bool(_in_sync()).is_true()
