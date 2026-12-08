# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The item ledger: atomic ownership, competing and repeated requests, capacity,
## reach, phases, saving and a seeded random hammering that checks nothing is
## duplicated or lost.

var _n: int = 0


func _req() -> StringName:
	_n += 1
	return StringName("r%d" % _n)


func _kind(id: StringName) -> HllItemLedger.Kind:
	var kind := HllItemLedger.Kind.new()
	kind.id = id
	return kind


func _cookie_kind() -> HllItemLedger.Kind:
	var kind := _kind(&"cookie")
	kind.consumable = true
	kind.use_effects = [{"quality": &"cookies_eaten", "op": "add", "value": 1}]
	return kind


func _lamp_kind() -> HllItemLedger.Kind:
	var kind := _kind(&"lamp")
	kind.usable_phases = [Phase.Id.NIGHT]
	kind.use_effects = [{"quality": &"has_light", "op": "set", "value": true}]
	return kind


func _vase_kind() -> HllItemLedger.Kind:
	var kind := _kind(&"vase")
	kind.pickable = false
	return kind


func _switch_kind() -> HllItemLedger.Kind:
	var kind := _kind(&"switch")
	kind.pickable = false
	kind.usable_in_world = true
	kind.use_effects = [{"quality": &"hall_light", "op": "set", "value": true}]
	return kind


func _reach_kind(id: StringName, reach: float) -> HllItemLedger.Kind:
	var kind := _kind(id)
	kind.reach = reach
	return kind


## Two spots (hall unlimited, shelf holds one), actors ana and bo, and a few items.
func _ledger() -> HllItemLedger:
	var ledger := HllItemLedger.new()
	for kind in [_kind(&"toy"), _cookie_kind(), _lamp_kind(), _vase_kind(), _switch_kind()]:
		assert_str(ledger.define_kind(kind)).is_empty()
	ledger.add_spot(&"hall")
	ledger.add_spot(&"shelf", 1)
	ledger.add_actor(&"ana")
	ledger.add_actor(&"bo")
	ledger.add_item(&"bear", &"toy", &"hall")
	ledger.add_item(&"duck", &"toy", &"hall")
	ledger.add_item(&"blocks", &"toy", &"hall")
	ledger.add_item(&"biscuit", &"cookie", &"hall")
	ledger.add_item(&"torch", &"lamp", &"hall")
	ledger.add_item(&"urn", &"vase", &"hall")
	ledger.add_item(&"wall_switch", &"switch", &"hall")
	return ledger


func _assert_sound(ledger: HllItemLedger) -> void:
	assert_array(ledger.check_invariants()).is_empty()


# --- setup -------------------------------------------------------------------


func test_setup_rejects_bad_or_repeated_definitions() -> void:
	var ledger := _ledger()
	assert_str(ledger.define_kind(_kind(&"toy"))).contains("already")
	assert_str(ledger.define_kind(_kind(&"Bad"))).is_not_empty()
	assert_str(ledger.define_kind(_reach_kind(&"far", -1.0))).is_not_empty()
	assert_str(ledger.define_kind(_reach_kind(&"nan", NAN))).is_not_empty()
	assert_str(ledger.add_spot(&"hall")).contains("exists")
	assert_str(ledger.add_spot(&"neg", -5)).is_not_empty()
	assert_str(ledger.add_actor(&"ana")).contains("present")
	assert_str(ledger.add_actor(&"Bad Id")).is_not_empty()
	assert_str(ledger.add_item(&"bear", &"toy", &"hall")).contains("exists")
	assert_str(ledger.add_item(&"new", &"nokind", &"hall")).contains("kind")
	assert_str(ledger.add_item(&"new", &"toy", &"nowhere")).contains("spot")
	assert_str(ledger.add_item(&"a", &"toy", &"shelf")).is_empty()
	assert_str(ledger.add_item(&"b", &"toy", &"shelf")).contains("full")
	_assert_sound(ledger)


# --- the four verbs ----------------------------------------------------------


func test_inspect_changes_nothing_and_names_the_text() -> void:
	var ledger := _ledger()
	var result := ledger.inspect(&"ana", &"bear", 10.0, _req())
	assert_bool(result.ok()).is_true()
	assert_str(result.text_key).is_equal("item.toy.inspect")
	assert_str(String(ledger.spot_of(&"bear"))).is_equal("hall")


func test_pick_up_moves_the_item_into_the_hands() -> void:
	var ledger := _ledger()
	assert_bool(ledger.pick_up(&"ana", &"bear", 10.0, _req()).ok()).is_true()
	assert_str(String(ledger.holder_of(&"bear"))).is_equal("ana")
	assert_str(String(ledger.spot_of(&"bear"))).is_empty()
	assert_array(ledger.held_by(&"ana")).is_equal([&"bear"])
	assert_array(ledger.items_at(&"hall")).not_contains([&"bear"])
	_assert_sound(ledger)


func test_put_down_puts_it_at_the_spot() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_bool(ledger.put_down(&"ana", &"bear", &"shelf", _req()).ok()).is_true()
	assert_str(String(ledger.spot_of(&"bear"))).is_equal("shelf")
	assert_array(ledger.held_by(&"ana")).is_empty()
	_assert_sound(ledger)


func test_use_returns_the_effects_and_keeps_a_reusable_item() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"torch", 0.0, _req())
	var result := ledger.use(&"ana", &"torch", 0.0, Phase.Id.NIGHT, _req())
	assert_bool(result.ok()).is_true()
	assert_array(result.effects).is_equal([{"quality": &"has_light", "op": "set", "value": true}])
	assert_array(ledger.held_by(&"ana")).is_equal([&"torch"])
	assert_bool(ledger.use(&"ana", &"torch", 0.0, Phase.Id.NIGHT, _req()).ok()).is_true()


func test_a_consumable_is_used_up_once() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"biscuit", 0.0, _req())
	var first := ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, _req())
	assert_bool(first.ok()).is_true()
	assert_int(first.effects.size()).is_equal(1)
	assert_bool(ledger.is_gone(&"biscuit")).is_true()
	assert_array(ledger.held_by(&"ana")).is_empty()
	var second := ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, _req())
	assert_int(second.code).is_equal(HllItemLedger.Code.NOT_AVAILABLE)
	assert_bool(ledger.has_item(&"biscuit")).is_true()
	_assert_sound(ledger)


func test_the_effects_of_a_use_cannot_be_changed_through_the_result() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"torch", 0.0, _req())
	var first := ledger.use(&"ana", &"torch", 0.0, Phase.Id.NIGHT, _req())
	first.effects[0]["value"] = false
	var second := ledger.use(&"ana", &"torch", 0.0, Phase.Id.NIGHT, _req())
	assert_bool(second.effects[0]["value"]).is_true()


func test_an_item_that_works_where_it_lies_can_be_used_in_the_world() -> void:
	var ledger := _ledger()
	assert_bool(ledger.use(&"ana", &"wall_switch", 20.0, Phase.Id.DAY, _req()).ok()).is_true()
	assert_int(ledger.use(&"ana", &"wall_switch", 500.0, Phase.Id.DAY, _req()).code).is_equal(
		HllItemLedger.Code.TOO_FAR
	)
	assert_int(ledger.pick_up(&"ana", &"wall_switch", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_ALLOWED
	)


func test_give_hands_an_item_to_another_actor() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_bool(ledger.give(&"ana", &"bear", &"bo", 30.0, _req()).ok()).is_true()
	assert_str(String(ledger.holder_of(&"bear"))).is_equal("bo")
	assert_array(ledger.held_by(&"ana")).is_empty()
	_assert_sound(ledger)


# --- refusals ----------------------------------------------------------------


func test_unknown_actors_items_and_spots_are_refused() -> void:
	var ledger := _ledger()
	assert_int(ledger.pick_up(&"ghost", &"bear", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_ACTOR
	)
	assert_int(ledger.pick_up(&"ana", &"nothing", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_ITEM
	)
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_int(ledger.put_down(&"ana", &"bear", &"nowhere", _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_SPOT
	)
	assert_array(ledger.held_by(&"ana")).is_equal([&"bear"])
	assert_int(ledger.give(&"ana", &"bear", &"ghost", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_ACTOR
	)
	assert_int(ledger.give(&"ana", &"bear", &"ana", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_ACTOR
	)


func test_the_actor_must_be_within_reach() -> void:
	var ledger := _ledger()
	for distance: float in [61.0, 1.0e9, INF, NAN, -1.0]:
		assert_int(ledger.pick_up(&"ana", &"bear", distance, _req()).code).is_equal(
			HllItemLedger.Code.TOO_FAR
		)
		assert_int(ledger.inspect(&"ana", &"bear", distance, _req()).code).is_equal(
			HllItemLedger.Code.TOO_FAR
		)
	assert_bool(ledger.pick_up(&"ana", &"bear", 60.0, _req()).ok()).is_true()
	_assert_sound(ledger)


func test_hands_hold_only_so_much() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	ledger.pick_up(&"ana", &"duck", 0.0, _req())
	assert_int(ledger.pick_up(&"ana", &"blocks", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.FULL
	)
	assert_str(String(ledger.spot_of(&"blocks"))).is_equal("hall")
	assert_int(ledger.give(&"ana", &"bear", &"bo", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.OK
	)
	ledger.pick_up(&"bo", &"blocks", 0.0, _req())
	assert_int(ledger.give(&"ana", &"duck", &"bo", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.FULL
	)
	assert_str(String(ledger.holder_of(&"duck"))).is_equal("ana")
	_assert_sound(ledger)


func test_a_spot_holds_only_so_much() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	ledger.pick_up(&"ana", &"duck", 0.0, _req())
	assert_bool(ledger.put_down(&"ana", &"bear", &"shelf", _req()).ok()).is_true()
	assert_int(ledger.put_down(&"ana", &"duck", &"shelf", _req()).code).is_equal(
		HllItemLedger.Code.FULL
	)
	assert_str(String(ledger.holder_of(&"duck"))).is_equal("ana")
	_assert_sound(ledger)


func test_only_the_holder_can_use_put_down_or_give() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_int(ledger.put_down(&"bo", &"bear", &"hall", _req()).code).is_equal(
		HllItemLedger.Code.NOT_HELD
	)
	assert_int(ledger.give(&"bo", &"bear", &"ana", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_HELD
	)
	assert_int(ledger.use(&"bo", &"bear", 0.0, Phase.Id.DAY, _req()).code).is_equal(
		HllItemLedger.Code.NOT_HELD
	)
	assert_int(ledger.inspect(&"bo", &"bear", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	assert_str(String(ledger.holder_of(&"bear"))).is_equal("ana")


func test_an_item_can_only_be_used_in_its_phases() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"torch", 0.0, _req())
	assert_int(ledger.use(&"ana", &"torch", 0.0, Phase.Id.DAY, _req()).code).is_equal(
		HllItemLedger.Code.NOT_ALLOWED
	)
	assert_bool(ledger.use(&"ana", &"torch", 0.0, Phase.Id.NIGHT, _req()).ok()).is_true()


func test_an_item_that_is_gone_cannot_be_touched() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"biscuit", 0.0, _req())
	ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, _req())
	assert_int(ledger.pick_up(&"bo", &"biscuit", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	assert_int(ledger.inspect(&"bo", &"biscuit", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	assert_int(ledger.put_down(&"ana", &"biscuit", &"hall", _req()).code).is_equal(
		HllItemLedger.Code.NOT_HELD
	)


# --- competing and repeated requests ----------------------------------------


func test_two_actors_going_for_one_item_get_it_once() -> void:
	var ledger := _ledger()
	var first := ledger.pick_up(&"ana", &"bear", 5.0, _req())
	var second := ledger.pick_up(&"bo", &"bear", 5.0, _req())
	assert_bool(first.ok()).is_true()
	assert_int(second.code).is_equal(HllItemLedger.Code.NOT_AVAILABLE)
	assert_str(String(ledger.holder_of(&"bear"))).is_equal("ana")
	assert_int(ledger.held_by(&"bo").size()).is_equal(0)
	_assert_sound(ledger)


func test_the_same_item_cannot_be_given_to_two_people_at_once() -> void:
	var ledger := _ledger()
	ledger.add_actor(&"cy")
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_bool(ledger.give(&"ana", &"bear", &"bo", 0.0, _req()).ok()).is_true()
	assert_int(ledger.give(&"ana", &"bear", &"cy", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.NOT_HELD
	)
	assert_array(ledger.held_by(&"bo")).is_equal([&"bear"])
	assert_array(ledger.held_by(&"cy")).is_empty()


func test_a_repeated_request_id_returns_the_first_answer_and_does_nothing() -> void:
	var ledger := _ledger()
	assert_bool(ledger.pick_up(&"ana", &"biscuit", 0.0, &"same").ok()).is_true()
	var replay := ledger.pick_up(&"ana", &"biscuit", 0.0, &"same")
	assert_bool(replay.ok()).is_true()
	assert_bool(replay.duplicate).is_true()
	assert_array(ledger.held_by(&"ana")).is_equal([&"biscuit"])


func test_a_repeated_use_does_not_apply_its_effects_twice() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"biscuit", 0.0, _req())
	var first := ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, &"eat")
	var replay := ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, &"eat")
	assert_bool(first.duplicate).is_false()
	assert_bool(replay.duplicate).is_true()
	assert_int(replay.effects.size()).is_equal(1)
	assert_bool(ledger.is_gone(&"biscuit")).is_true()


func test_a_repeated_refusal_stays_a_refusal_even_if_the_world_changed() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	assert_int(ledger.pick_up(&"bo", &"bear", 0.0, &"try").code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	ledger.put_down(&"ana", &"bear", &"hall", _req())
	assert_int(ledger.pick_up(&"bo", &"bear", 0.0, &"try").code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	assert_bool(ledger.pick_up(&"bo", &"bear", 0.0, _req()).ok()).is_true()


func test_request_ids_are_per_actor() -> void:
	var ledger := _ledger()
	assert_bool(ledger.pick_up(&"ana", &"bear", 0.0, &"x").ok()).is_true()
	assert_bool(ledger.pick_up(&"bo", &"duck", 0.0, &"x").ok()).is_true()


func test_old_answers_are_forgotten_after_the_limit() -> void:
	var ledger := _ledger()
	ledger.inspect(&"ana", &"bear", 0.0, &"first")
	for i in HllItemLedger.RECENT_LIMIT:
		ledger.inspect(&"ana", &"bear", 0.0, StringName("n%d" % i))
	assert_bool(ledger.inspect(&"ana", &"bear", 0.0, &"first").duplicate).is_false()


func test_a_missing_or_huge_request_id_is_refused() -> void:
	var ledger := _ledger()
	assert_int(ledger.pick_up(&"ana", &"bear", 0.0, &"").code).is_equal(HllItemLedger.Code.INVALID)
	var huge := StringName("x".repeat(HllItemLedger.MAX_REQUEST_ID_LENGTH + 1))
	assert_int(ledger.pick_up(&"ana", &"bear", 0.0, huge).code).is_equal(HllItemLedger.Code.INVALID)
	assert_array(ledger.held_by(&"ana")).is_empty()


# --- leaving and loading -----------------------------------------------------


func test_an_actor_who_leaves_drops_everything_where_they_stand() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	ledger.pick_up(&"ana", &"duck", 0.0, _req())
	assert_str(ledger.remove_actor(&"ana", &"hall")).is_empty()
	assert_array(ledger.items_at(&"hall")).contains([&"bear", &"duck"])
	assert_int(ledger.pick_up(&"ana", &"bear", 0.0, _req()).code).is_equal(
		HllItemLedger.Code.UNKNOWN_ACTOR
	)
	_assert_sound(ledger)


func test_leaving_into_a_full_spot_changes_nothing() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	ledger.pick_up(&"ana", &"duck", 0.0, _req())
	assert_str(ledger.remove_actor(&"ana", &"shelf")).contains("full")
	assert_array(ledger.held_by(&"ana")).is_equal([&"bear", &"duck"])
	assert_str(ledger.remove_actor(&"ghost", &"hall")).contains("unknown")
	assert_str(ledger.remove_actor(&"ana", &"nowhere")).contains("unknown")


func test_a_saved_ledger_restores_exactly() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	ledger.pick_up(&"ana", &"biscuit", 0.0, _req())
	ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.DAY, _req())
	ledger.pick_up(&"bo", &"duck", 0.0, _req())
	ledger.put_down(&"bo", &"duck", &"shelf", _req())
	var saved := JSON.parse_string(JSON.stringify(ledger.to_dict())) as Dictionary
	var other := _ledger()
	other.add_actor(&"cy")
	assert_str(other.restore(saved)).is_empty()
	assert_dict(other.to_dict()).is_equal(ledger.to_dict())
	assert_bool(other.is_gone(&"biscuit")).is_true()
	assert_str(String(other.holder_of(&"bear"))).is_equal("ana")
	_assert_sound(other)


func test_items_held_by_absent_actors_can_be_put_down_after_a_load() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	var other := HllItemLedger.new()
	for kind in [_kind(&"toy"), _cookie_kind(), _lamp_kind(), _vase_kind(), _switch_kind()]:
		other.define_kind(kind)
	other.add_spot(&"hall")
	assert_str(other.restore(ledger.to_dict())).is_empty()
	assert_str(String(other.holder_of(&"bear"))).is_equal("ana")
	assert_str(other.release_absent(&"hall")).is_empty()
	assert_str(String(other.spot_of(&"bear"))).is_equal("hall")


func test_a_bad_save_changes_nothing() -> void:
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, _req())
	var before := ledger.to_dict()
	var bad: Array = [
		null,
		"text",
		{},
		{"items": []},
		{"items": {"Bad Id": {"kind": "toy", "place": "gone"}}},
		{"items": {"x": "not a dict"}},
		{"items": {"x": {"kind": "ghost_kind", "place": "gone"}}},
		{"items": {"x": {"kind": "toy"}}},
		{"items": {"x": {"kind": "toy", "place": 5}}},
		{"items": {"x": {"kind": "toy", "place": "world:nowhere"}}},
		{"items": {"x": {"kind": "toy", "place": "held:Bad Id"}}},
		{"items": {"x": {"kind": "toy", "place": "somewhere"}}},
		{
			"items":
			{
				"a": {"kind": "toy", "place": "world:shelf"},
				"b": {"kind": "toy", "place": "world:shelf"}
			}
		},
		{
			"items":
			{
				"a": {"kind": "toy", "place": "held:ana"},
				"b": {"kind": "toy", "place": "held:ana"},
				"c": {"kind": "toy", "place": "held:ana"}
			}
		},
	]
	for data: Variant in bad:
		assert_str(ledger.restore(data)).is_not_empty()
	assert_dict(ledger.to_dict()).is_equal(before)


# --- untrusted requests ------------------------------------------------------


func _payload(overrides: Dictionary = {}) -> Dictionary:
	var data := {"id": "p1", "verb": "pick_up", "item": "bear"}
	data.merge(overrides, true)
	return data


func test_a_wellformed_client_request_is_carried_out() -> void:
	var ledger := _ledger()
	var result := ledger.apply_request(&"ana", 10.0, Phase.Id.DAY, _payload())
	assert_bool(result.ok()).is_true()
	assert_str(String(ledger.holder_of(&"bear"))).is_equal("ana")
	var down := ledger.apply_request(
		&"ana", 0.0, Phase.Id.DAY, {"id": "p2", "verb": "put_down", "item": "bear", "spot": "shelf"}
	)
	assert_bool(down.ok()).is_true()
	assert_str(String(ledger.spot_of(&"bear"))).is_equal("shelf")


func test_malformed_client_requests_are_refused_without_effect() -> void:
	var ledger := _ledger()
	var before := ledger.to_dict()
	var bad: Array = [
		null,
		"pick_up",
		[],
		{},
		_payload({"id": ""}),
		_payload({"id": 5}),
		_payload({"id": "x".repeat(65)}),
		_payload({"verb": "steal"}),
		_payload({"verb": 7}),
		_payload({"item": 7}),
		_payload({"item": "Bad Id"}),
		_payload({"spot": ["x"]}),
		_payload({"to": {}}),
		_payload({"extra": "field"}),
		{"id": "p", "verb": "pick_up", 5: "int key", "item": "bear"},
	]
	for payload: Variant in bad:
		var result := ledger.apply_request(&"ana", 0.0, Phase.Id.DAY, payload)
		assert_bool(result.ok()).is_false()
	assert_dict(ledger.to_dict()).is_equal(before)


func test_a_client_request_cannot_name_another_actor_through_the_payload() -> void:
	var ledger := _ledger()
	var result := ledger.apply_request(&"ana", 0.0, Phase.Id.DAY, _payload({"actor": "bo"}))
	assert_int(result.code).is_equal(HllItemLedger.Code.INVALID)
	assert_array(ledger.held_by(&"bo")).is_empty()


# --- hammering ---------------------------------------------------------------


func test_random_requests_never_duplicate_or_lose_an_item() -> void:
	var ledger := _ledger()
	ledger.add_actor(&"cy", 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	var items := ledger.item_ids()
	var actors: Array[StringName] = [&"ana", &"bo", &"cy"]
	var spots: Array[StringName] = [&"hall", &"shelf", &"nowhere"]
	var distances: Array[float] = [0.0, 30.0, 60.0, 61.0, 500.0, NAN]
	for step in 4000:
		var actor: StringName = actors[rng.randi() % actors.size()]
		var item: StringName = items[rng.randi() % items.size()]
		var distance: float = distances[rng.randi() % distances.size()]
		var request_id := StringName("s%d" % (step % 300))
		match rng.randi() % 5:
			0:
				ledger.inspect(actor, item, distance, request_id)
			1:
				ledger.pick_up(actor, item, distance, request_id)
			2:
				ledger.use(actor, item, distance, Phase.Id.NIGHT, request_id)
			3:
				ledger.put_down(actor, item, spots[rng.randi() % spots.size()], request_id)
			4:
				ledger.give(actor, item, actors[rng.randi() % actors.size()], distance, request_id)
		if step % 50 == 0:
			assert_array(ledger.check_invariants()).is_empty()
			assert_array(ledger.item_ids()).is_equal(items)
			var total := 0
			for spot in [&"hall", &"shelf"]:
				total += ledger.items_at(spot).size()
			for who in actors:
				total += ledger.held_by(who).size()
			for item_id in items:
				if ledger.is_gone(item_id):
					total += 1
			assert_int(total).is_equal(items.size())
	_assert_sound(ledger)


func test_has_actor_follows_seating_and_removal() -> void:
	var ledger := _ledger()
	assert_bool(ledger.has_actor(&"newcomer")).is_false()
	assert_str(ledger.add_actor(&"newcomer")).is_empty()
	assert_bool(ledger.has_actor(&"newcomer")).is_true()
	assert_str(ledger.remove_actor(&"newcomer", &"hall")).is_empty()
	assert_bool(ledger.has_actor(&"newcomer")).is_false()
