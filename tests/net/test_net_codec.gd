extends GdUnitTestSuite
## The schemas and helpers that stand between the wire and the game.


func test_kind_text_accepts_only_lower_snake_case_names() -> void:
	assert_str(HllNetCodec.kind_text(&"battle_act")).is_equal("battle_act")
	assert_str(HllNetCodec.kind_text("house_q")).is_equal("house_q")
	for bad: Variant in ["", "Upper", "1abc", "a b", "x".repeat(65), 5, null, [], {}, "a-b"]:
		assert_str(HllNetCodec.kind_text(bad)).is_empty()


func test_is_whole_accepts_ints_and_whole_floats_only() -> void:
	assert_bool(HllNetCodec.is_whole(5)).is_true()
	assert_bool(HllNetCodec.is_whole(5.0)).is_true()
	for bad: Variant in [5.5, NAN, INF, "5", null, 1.0e30, true]:
		assert_bool(HllNetCodec.is_whole(bad)).is_false()


func test_plain_makes_text_keys_and_removes_non_finite_numbers() -> void:
	var data: Dictionary = {&"a": [&"b", NAN, INF, 2], 3: {&"c": 1.5}, "d": Vector2(1, 2)}
	var out: Dictionary = HllNetCodec.plain(data)
	assert_array(out.keys()).contains_exactly_in_any_order(["a", "3", "d"])
	assert_array(out["a"]).is_equal(["b", 0.0, 0.0, 2])
	assert_bool(out["d"] is String).is_true()
	assert_float(out["3"]["c"]).is_equal(1.5)


func test_digest_ignores_key_order_and_notices_a_changed_value() -> void:
	var a: Dictionary = {"x": 1, "y": [1, 2], "z": {"p": true, "q": "t"}}
	var b: Dictionary = {"z": {"q": "t", "p": true}, "y": [1, 2], "x": 1}
	assert_str(HllNetCodec.digest(a)).is_equal(HllNetCodec.digest(b))
	b["y"] = [1, 3]
	assert_str(HllNetCodec.digest(a)).is_not_equal(HllNetCodec.digest(b))
	assert_str(HllNetCodec.digest({"n": 1})).is_not_equal(HllNetCodec.digest({"n": 1.5}))


func test_dictionary_equality_is_by_value_for_nested_data() -> void:
	# The replica host relies on this to decide which keys changed.
	var a: Dictionary = {"k": {"list": [1, {"deep": 2}]}}
	var b: Dictionary = {"k": {"list": [1, {"deep": 2}]}}
	assert_bool(a["k"] == b["k"]).is_true()
	b["k"]["list"][1]["deep"] = 3
	assert_bool(a["k"] == b["k"]).is_false()


func test_check_event_limits_depth_size_and_types() -> void:
	assert_str(HllNetCodec.check_event({"a": [1, 2.5, "t", null, true, Vector2.ONE]})).is_empty()
	var deep: Variant = 1
	for i in 40:
		deep = [deep]
	assert_str(HllNetCodec.check_event({"d": deep})).is_not_empty()
	(
		assert_str(HllNetCodec.check_event({"s": "x".repeat(HllNetCodec.EVENT_MAX_STRING + 1)}))
		. is_not_empty()
	)
	assert_str(HllNetCodec.check_event({"n": NAN})).is_not_empty()
	var wide: Array = []
	wide.resize(HllNetCodec.EVENT_NODE_BUDGET + 10)
	wide.fill(1)
	assert_str(HllNetCodec.check_event({"w": wide})).is_not_empty()
	assert_str(HllNetCodec.check_event({Vector2.ONE: 1})).is_not_empty()
	assert_str(HllNetCodec.check_event({"o": auto_free(Node.new())})).is_not_empty()


func _look(clothing: int, skin: int) -> Dictionary:
	return (
		HllLook.default_look().with_color(&"clothing", clothing).with_color(&"skin", skin).to_wire()
	)


func test_peers_survive_the_wire_and_damaged_lists_are_refused() -> void:
	var peers: Dictionary = {
		1: {"name": "Host", "color": 0, "ready": false, "pid": 1, "look": _look(0, 0)},
		7: {"name": "Kid", "color": 3, "ready": true, "pid": 2, "look": _look(4, 1)},
	}
	var parsed: Dictionary = HllNetCodec.peers_from_wire(HllNetCodec.peers_to_wire(peers))
	assert_str(parsed["error"]).is_empty()
	assert_array(parsed["peers"].keys()).contains_exactly_in_any_order([1, 7])
	assert_int(HllLook.parse(parsed["peers"][7]["look"]).look.colors[&"clothing"]).is_equal(4)
	var wire: Dictionary = HllNetCodec.peers_to_wire(peers)
	var bad_lists: Array = [
		5,
		{"x": peers[1]},
		{"0": peers[1]},
		{"1": {"name": "", "color": 0, "ready": false, "pid": 1, "look": _look(0, 0)}},
		{"1": {"name": "n", "color": 99, "ready": false, "pid": 1, "look": _look(0, 0)}},
		{"1": {"name": "n", "color": 0, "ready": "yes", "pid": 1, "look": _look(0, 0)}},
		{"1": {"name": "n", "color": 0, "ready": false, "pid": 0, "look": _look(0, 0)}},
		{"1": {"name": "n", "color": 0, "ready": false, "pid": 1, "look": _look(0, 0), "extra": 1}},
		{"1": {"name": "n", "color": 0, "ready": false, "pid": 1}},
		{
			"1":
			{"name": "n", "color": 0, "ready": false, "pid": 1, "look": {"onesie": 1, "skin": 1}}
		},
		{"1": {"name": "n", "color": 0, "ready": false, "pid": 1, "look": _look(99, 0)}},
		{"1": 5},
	]
	for bad: Variant in bad_lists:
		var result: Dictionary = HllNetCodec.peers_from_wire(bad)
		assert_str(result["error"]).is_not_empty()
		assert_bool(result["peers"].is_empty()).is_true()
	assert_int(wire.size()).is_equal(2)


func test_a_journal_domain_must_be_numbered_without_gaps_and_valid() -> void:
	var entries: Array[Dictionary] = [
		{"day": 0, "kind": &"story", "id": &"a", "data": {}},
		{"day": 1, "kind": &"story", "id": &"b", "data": {"x": 1}},
	]
	var domain: Dictionary = HllNetCodec.journal_to_domain(entries)
	assert_str(HllNetCodec.check_journal_domain(domain)).is_empty()
	assert_int(HllNetCodec.journal_from_domain(domain).size()).is_equal(2)
	var gap: Dictionary = domain.duplicate(true)
	gap.erase("0")
	assert_str(HllNetCodec.check_journal_domain(gap)).is_not_empty()
	var broken: Dictionary = domain.duplicate(true)
	broken["1"]["day"] = -4
	assert_str(HllNetCodec.check_journal_domain(broken)).is_not_empty()
	assert_str(HllNetCodec.check_journal_domain([])).is_not_empty()


func test_welcome_and_ack_specs_refuse_damaged_messages() -> void:
	var good_welcome: Dictionary = {
		"ok": true,
		"reason": "",
		"pid": 2,
		"token": "0123456789abcdef0123456789abcdef",
		"epoch": 5,
		"resumed": false,
		"version": 2,
	}
	assert_str(HllSchema.validate(good_welcome, HllNetCodec.welcome_spec())).is_empty()
	for field: String in ["pid", "token", "epoch"]:
		var bad: Dictionary = good_welcome.duplicate()
		bad[field] = "nope"
		assert_str(HllSchema.validate(bad, HllNetCodec.welcome_spec())).is_not_empty()
	var good_ack: Dictionary = {"id": 3, "ok": false, "kind": "x", "reason": "no"}
	assert_str(HllSchema.validate(good_ack, HllNetCodec.ack_spec())).is_empty()
	good_ack["id"] = -1
	assert_str(HllSchema.validate(good_ack, HllNetCodec.ack_spec())).is_not_empty()
