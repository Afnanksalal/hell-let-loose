# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The host's side of the household: what it measures itself (position, room, reach), the
## requests it turns into engine requests, the parent's sightings, the bedtime escape, the
## story's changes and the plain data it gives the scene.

const BABY: StringName = &"ana"
const HALL_DOG := Vector2(1760, 345)
const HALL_VASE := Vector2(1400, 262)
const JAR := Vector2(2150, 120)

var _now: Array[int] = [0]
var _host: HllHouseHost
var _ids: int = 0


func before_test() -> void:
	_now[0] = 0
	_ids = 0
	_host = HllHouseHost.new(func() -> int: return _now[0])
	assert_str(_host.setup(7, [BABY])).is_empty()


func _wait(seconds: float) -> void:
	_now[0] += roundi(seconds * 1000.0)
	_host.tick()


func _act(verb: String, fields: Dictionary = {}) -> HllHouseholdResult:
	_ids += 1
	var payload := fields.duplicate()
	payload["id"] = "t%d" % _ids
	payload["verb"] = verb
	return _host.act(BABY, payload)


# --- position, room and reach ----------------------------------------------------------


func test_a_claimed_jump_is_cut_to_what_a_baby_can_walk() -> void:
	var start := _host.position_of(BABY)
	var got := _host.report_position(BABY, Vector2(2850, 330))
	assert_float(got.distance_to(start)).is_less_equal(HllHouseHost.POSITION_SLACK + 0.01)
	assert_str(String(_host.room_of(BABY))).is_equal("nursery")


func test_with_time_the_baby_gets_where_it_says() -> void:
	_wait(10.0)
	var got := _host.report_position(BABY, HALL_DOG)
	assert_vector(got).is_equal(HALL_DOG)
	assert_str(String(_host.room_of(BABY))).is_equal("hall")


func test_a_position_that_is_not_a_number_changes_nothing() -> void:
	var start := _host.position_of(BABY)
	assert_vector(_host.report_position(BABY, Vector2(NAN, 3.0))).is_equal(start)
	assert_vector(_host.report_position(&"nobody", Vector2(1, 1))).is_equal(
		HllHouseLayout.BABY_START
	)


func test_the_flashlight_is_taken_once_and_only_from_within_reach() -> void:
	var far := _act("take", {"kind": "flashlight", "at": "flashlight"})
	assert_bool(far.ok()).is_false()
	assert_int(far.code).is_equal(HllHouseholdResult.Code.TOO_FAR)
	assert_bool(_host.snapshot(BABY)["held"].has("flashlight")).is_false()
	_host.place(BABY, HllHouseLayout.interactable_position(&"flashlight"))
	assert_bool(_act("take", {"kind": "flashlight", "at": "flashlight"}).ok()).is_true()
	assert_array(_host.snapshot(BABY)["held"]).contains(["flashlight"])
	assert_bool(_host.snapshot(BABY)["flashlight_free"]).is_false()
	var again := _act("take", {"kind": "flashlight", "at": "flashlight"})
	assert_bool(again.ok()).is_false()


func test_a_thing_named_at_no_place_cannot_be_reached() -> void:
	_host.place(BABY, HllHouseLayout.interactable_position(&"flashlight"))
	var result := _act("take", {"kind": "flashlight", "at": "wardrobe"})
	assert_bool(result.ok()).is_false()
	assert_int(result.code).is_equal(HllHouseholdResult.Code.INVALID)
	assert_bool(_host.snapshot(BABY)["held"].has("flashlight")).is_false()


# --- cookies, the dog and the vase -----------------------------------------------------


func test_a_cookie_is_taken_and_eaten_and_counted() -> void:
	_host.place(BABY, JAR)
	assert_bool(_act("take", {"kind": "cookie", "at": "cookie_jar"}).ok()).is_true()
	var ate := _act("eat", {"kind": "cookie", "at": "cookie_jar"})
	assert_bool(ate.ok()).is_true()
	assert_int(_host.engine.cookies_eaten).is_equal(1)
	assert_array(ate.of_type(&"power_gained")).is_not_empty()


func test_the_dog_needs_a_cookie_in_hand() -> void:
	_host.place(BABY, HALL_DOG)
	var empty := _act("feed_dog", {"kind": "cookie", "at": "dog"})
	assert_bool(empty.ok()).is_false()
	assert_bool(_host.engine.dog_friend).is_false()
	_host.place(BABY, JAR)
	_act("take", {"kind": "cookie", "at": "cookie_jar"})
	_host.place(BABY, HALL_DOG)
	assert_bool(_act("feed_dog", {"kind": "cookie", "at": "dog"}).ok()).is_true()
	assert_bool(_host.engine.dog_friend).is_true()
	assert_bool(_host.snapshot(BABY)["dog_friend"]).is_true()


func test_the_vase_breaks_once() -> void:
	_host.place(BABY, HALL_VASE)
	assert_bool(_act("break_vase", {"at": "vase"}).ok()).is_true()
	assert_bool(_host.snapshot(BABY)["vase_gone"]).is_true()
	assert_bool(_act("break_vase", {"at": "vase"}).ok()).is_false()


func test_hands_hold_two_things_but_the_battle_bottle_is_extra() -> void:
	_host.place(BABY, HllHouseLayout.interactable_position(&"blanket"))
	assert_bool(_act("take", {"kind": "blanket", "at": "blanket"}).ok()).is_true()
	_host.place(BABY, HllHouseLayout.interactable_position(&"flashlight"))
	assert_bool(_act("take", {"kind": "flashlight", "at": "flashlight"}).ok()).is_true()
	assert_int(HllHouseItems.carried(_host.engine.ledger, BABY)).is_equal(2)
	var problems := HllBattleItems.restock(_host.engine.ledger, [BABY], 0)
	assert_array(problems).is_empty()
	assert_str(String(HllBattleItems.bottle_of(_host.engine.ledger, BABY))).is_not_empty()


# --- malformed requests ----------------------------------------------------------------


func test_malformed_requests_are_refused_and_change_nothing() -> void:
	var before: Variant = HllSaveCodec.plain_data(_host.engine.to_dict())
	for payload: Variant in [
		"take",
		{"id": "a", "verb": "take", "surprise": 1},
		{"id": 3, "verb": "take"},
		{"id": "b", "verb": "take", "x": 1.0},
		{"id": "c", "verb": "take", "x": INF, "y": 0.0},
		{"id": "d", "verb": "take", "kind": "x".repeat(100)},
		{"id": "e", "verb": "take", "kind": "unicorn", "at": "flashlight"},
		{"id": "f", "verb": "fly"},
	]:
		var result := _host.act(BABY, payload)
		assert_bool(result.ok()).is_false()
		assert_str(result.reason).is_not_empty()
	assert_dict(HllSaveCodec.plain_data(_host.engine.to_dict())).is_equal(before)


# --- the parent's sightings ------------------------------------------------------------


func _stand_with_parent() -> void:
	var room := HllHouseHost.floor_room(_host.engine.supervision()["parent_room"])
	_host.place(BABY, HllHouseLayout.room_anchor(room))


func test_a_sighting_counts_only_where_the_parent_is() -> void:
	var room := HllHouseHost.floor_room(_host.engine.supervision()["parent_room"])
	var elsewhere: StringName = &"kitchen" if room != &"kitchen" else &"nursery"
	_host.place(BABY, HllHouseLayout.room_anchor(elsewhere))
	var before := _host.engine.suspicion.value
	var refused := _host.claim_seen(BABY, false)
	assert_bool(refused["accepted"]).is_false()
	assert_float(_host.engine.suspicion.value).is_equal(before)
	_stand_with_parent()
	var seen := _host.claim_seen(BABY, false)
	assert_bool(seen["accepted"]).is_true()
	assert_int(seen["caught"]).is_equal(1)
	assert_float(_host.engine.suspicion.value).is_greater(before)


func test_a_repeated_sighting_is_ignored_until_the_gap_passes() -> void:
	_stand_with_parent()
	assert_bool(_host.claim_seen(BABY, false)["accepted"]).is_true()
	assert_bool(_host.claim_seen(BABY, false)["accepted"]).is_false()


func test_the_third_sighting_of_a_day_plops_the_baby_in_the_crib() -> void:
	var last: Dictionary = {}
	for i in 3:
		_now[0] += HllHouseHost.SEEN_GAP_MSEC
		_stand_with_parent()
		last = _host.claim_seen(BABY, false)
		assert_bool(last["accepted"]).is_true()
	assert_bool(last["plopped"]).is_true()
	assert_vector(_host.position_of(BABY)).is_equal(HllHouseLayout.CRIB_PLOP)
	assert_int(_host.caught_of(BABY)).is_equal(0)


# --- bedtime -------------------------------------------------------------------------------


func _climb_out() -> void:
	for i in HllHouseholdTuning.load_default().climb_steps:
		_wait(1.0)
		assert_bool(_act("climb", {"at": "crib"}).ok()).is_true()


func test_a_baby_only_escapes_after_climbing_out_and_leaving_the_nursery() -> void:
	assert_bool(_host.enter_phase(Phase.Id.SUNSET, 0).ok()).is_true()
	assert_bool(_host.escaped(BABY)).is_false()
	_host.place(BABY, HllHouseLayout.FRONT_DOOR)
	assert_bool(_host.escaped(BABY)).is_false()  # still in the crib, as far as the house knows
	_host.place(BABY, HllHouseLayout.BABY_START)
	_climb_out()
	assert_int(_host.snapshot(BABY)["stage"]).is_equal(HllEscape.Stage.FLOOR)
	_host.place(BABY, HllHouseLayout.FRONT_DOOR)
	assert_bool(_host.escaped(BABY)).is_true()


func test_entering_the_phase_the_household_is_in_changes_nothing() -> void:
	var before: Variant = HllSaveCodec.plain_data(_host.engine.to_dict())
	assert_bool(_host.enter_phase(Phase.Id.DAY, 0).ok()).is_true()
	assert_dict(HllSaveCodec.plain_data(_host.engine.to_dict())).is_equal(before)


func test_the_night_leaves_household_things_at_home() -> void:
	_host.place(BABY, HllHouseLayout.interactable_position(&"flashlight"))
	_act("take", {"kind": "flashlight", "at": "flashlight"})
	HllBattleItems.restock(_host.engine.ledger, [BABY], 0)
	assert_array(_host.put_down_for_night()).is_empty()
	var held := _host.engine.ledger.held_by(BABY)
	assert_int(held.size()).is_equal(1)
	assert_str(String(_host.engine.ledger.kind_of(held[0]))).is_equal(String(HllBattleItems.KIND))
	assert_str(String(_host.engine.ledger.spot_of(HllHouseItems.FLASHLIGHT))).is_equal(
		String(HllHouseItems.SPOT_SHELF)
	)


# --- the story's changes ------------------------------------------------------------------


func test_a_story_choice_moves_suspicion_under_its_own_cause() -> void:
	var state := CampaignState.new()
	_host.engine.mirror_to(state)
	state.add_q(&"suspicion", 12.0)
	var result := _host.engine.adopt_story(state, BABY)
	assert_float(_host.engine.suspicion.value).is_equal_approx(12.0, 0.0001)
	var entry: Dictionary = result.of_type(&"suspicion")[0]["entry"]
	assert_str(String(entry["cause"])).is_equal("story_choice")
	assert_str(String(entry["reason"])).contains("story")


func test_the_story_can_break_the_vase_befriend_the_dog_and_hand_over_the_light() -> void:
	var state := CampaignState.new()
	_host.engine.mirror_to(state)
	state.set_q(&"vase_broken", true)
	state.set_q(&"dog_friend", true)
	state.set_q(&"has_flashlight", true)
	_host.engine.adopt_story(state, BABY)
	assert_bool(_host.engine.ledger.is_gone(HllHouseItems.VASE)).is_true()
	assert_bool(_host.engine.dog_friend).is_true()
	assert_str(String(_host.engine.ledger.holder_of(HllHouseItems.FLASHLIGHT))).is_equal(
		String(BABY)
	)
	var again := CampaignState.new()
	_host.engine.mirror_to(again)
	assert_bool(again.has_flag(&"has_flashlight")).is_true()


func test_a_story_change_for_an_unknown_baby_only_touches_shared_facts() -> void:
	var state := CampaignState.new()
	_host.engine.mirror_to(state)
	state.set_q(&"vase_broken", true)
	_host.engine.adopt_story(state, &"nobody")
	assert_bool(_host.engine.ledger.is_gone(HllHouseItems.VASE)).is_false()


# --- what the scene sees -------------------------------------------------------------------


func test_the_snapshot_is_plain_data_and_says_what_the_baby_needs() -> void:
	var view := _host.snapshot(BABY)
	assert_dict(HllSaveCodec.plain_data(view)).is_equal(view)
	assert_int((view["needs"] as Array).size()).is_equal(HllHouseholdTuning.NEEDS.size())
	assert_str(String(view["parent_room"])).is_not_empty()
	assert_array(_host.snapshots().keys()).is_equal([String(BABY)])


func test_public_events_keep_only_small_plain_values() -> void:
	var result := HllHouseholdResult.new()
	result.events.append({"type": &"noise", "room": &"hall", "heard": true, "huge": [1, 2, 3]})
	for i in 30:
		result.events.append({"type": &"tick"})
	var shown := HllHouseHost.public_events(result)
	assert_int(shown.size()).is_equal(HllHouseHost.EVENT_LIMIT)
	assert_dict(shown[0]).is_equal({"type": "noise", "room": "hall", "heard": true})


func test_the_local_link_answers_and_refreshes_the_view() -> void:
	var local := HllLocalHouse.new(_host, BABY)
	var answers: Array[Dictionary] = []
	_host.place(BABY, HllHouseLayout.interactable_position(&"flashlight"))
	local.link.request(
		&"take",
		{"kind": "flashlight", "at": "flashlight"},
		HllHouseLayout.interactable_position(&"flashlight"),
		func(answer: Dictionary) -> void: answers.append(answer)
	)
	assert_int(answers.size()).is_equal(1)
	assert_bool(answers[0]["ok"]).is_true()
	assert_bool(local.link.holds(&"flashlight")).is_true()
