# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The household upgrades (D080): `carry_extra` raises what a baby may carry from two to
## three and `night_sight` shows which room the parent goes to next. Both come from
## HllCampaignProgress.has_function and nothing else; without the upgrade the base rules
## hold exactly.

const BABY: StringName = &"ana"

var _now: Array[int] = [0]
var _host: HllHouseHost
var _ids: int = 0


func before_test() -> void:
	_now[0] = 0
	_ids = 0
	_host = HllHouseHost.new(func() -> int: return _now[0])
	assert_str(_host.setup(7, [BABY])).is_empty()


## Equipment that owns `upgrade` (and what it requires).
func _owning(upgrade: StringName) -> HllCampaignProgress:
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 20
	progress.balances[&"nightmare_essence"] = 20
	if upgrade == &"wagon_lantern":
		assert_bool(progress.buy_upgrade(&"wagon_hitch").ok()).is_true()
	assert_bool(progress.buy_upgrade(upgrade).ok()).is_true()
	return progress


func _act(verb: String, fields: Dictionary) -> HllHouseholdResult:
	_ids += 1
	var payload := fields.duplicate()
	payload["id"] = "t%d" % _ids
	payload["verb"] = verb
	return _host.act(BABY, payload)


func _take(kind: String, at: String) -> HllHouseholdResult:
	_host.place(BABY, HllHouseLayout.interactable_position(StringName(at)))
	return _act("take", {"kind": kind, "at": at})


func _fill_two_hands() -> void:
	assert_bool(_take("blanket", "blanket").ok()).is_true()
	assert_bool(_take("flashlight", "flashlight").ok()).is_true()


# --- carry_extra ---------------------------------------------------------------------------


func test_without_the_upgrade_a_third_thing_does_not_fit() -> void:
	_fill_two_hands()
	var third := _take("toy", "toy_pile")
	assert_bool(third.ok()).is_false()
	assert_int(third.code).is_equal(HllHouseholdResult.Code.NOT_ALLOWED)
	assert_int(HllHouseItems.carried(_host.engine.ledger, BABY)).is_equal(2)
	assert_int(_host.engine.hold_limit()).is_equal(HllHouseItems.HOLD_LIMIT)


func test_with_the_upgrade_a_baby_carries_three_and_no_more() -> void:
	_host.engine.progress = _owning(&"wagon_hitch")
	_fill_two_hands()
	assert_bool(_take("toy", "toy_pile").ok()).is_true()
	assert_int(HllHouseItems.carried(_host.engine.ledger, BABY)).is_equal(3)
	assert_int(_host.engine.hold_limit()).is_equal(3)
	var fourth := _take("cookie", "cookie_jar")
	assert_bool(fourth.ok()).is_false()
	assert_int(HllHouseItems.carried(_host.engine.ledger, BABY)).is_equal(3)


func test_the_battle_bottle_still_has_a_free_hand_with_three_things_held() -> void:
	_host.engine.progress = _owning(&"wagon_hitch")
	_fill_two_hands()
	assert_bool(_take("toy", "toy_pile").ok()).is_true()
	assert_array(HllBattleItems.restock(_host.engine.ledger, [BABY], 0)).is_empty()
	assert_str(String(HllBattleItems.bottle_of(_host.engine.ledger, BABY))).is_not_empty()
	assert_array(_host.engine.ledger.check_invariants()).is_empty()


func test_losing_the_upgrade_keeps_what_is_held_and_takes_no_more() -> void:
	_host.engine.progress = _owning(&"wagon_hitch")
	_fill_two_hands()
	assert_bool(_take("toy", "toy_pile").ok()).is_true()
	_host.engine.progress = null
	assert_int(HllHouseItems.carried(_host.engine.ledger, BABY)).is_equal(3)
	assert_bool(_take("cookie", "cookie_jar").ok()).is_false()


func test_the_carry_limit_does_not_depend_on_other_upgrades() -> void:
	_host.engine.progress = _owning(&"rattle_shockwave")
	assert_int(_host.engine.hold_limit()).is_equal(HllHouseItems.HOLD_LIMIT)
	assert_bool(_host.engine.has_function(&"shockwave")).is_true()
	assert_bool(_host.engine.has_function(&"carry_extra")).is_false()


# --- night_sight ---------------------------------------------------------------------------


func test_without_the_upgrade_the_next_room_is_not_shown() -> void:
	var view := _host.snapshot(BABY)
	assert_str(String(view["parent_next"])).is_empty()
	for line: String in view["explain"]:
		assert_bool(line.contains("will check")).is_false()


func test_with_the_upgrade_the_parent_next_room_is_shown_and_explained() -> void:
	_host.engine.progress = _owning(&"wagon_lantern")
	var view := _host.snapshot(BABY)
	# The routine opens in the kitchen and moves to the hall.
	assert_str(String(view["parent_room"])).is_equal("kitchen")
	assert_str(String(view["parent_next"])).is_equal("hall")
	assert_str(String((view["explain"] as Array)[0])).contains("hall")


func test_the_next_room_follows_the_routine_as_time_passes() -> void:
	_host.engine.progress = _owning(&"wagon_lantern")
	_now[0] += 31000
	_host.tick()
	var view := _host.snapshot(BABY)
	assert_str(String(view["parent_room"])).is_equal("hall")
	assert_str(String(view["parent_next"])).is_not_empty()
	assert_str(String(view["parent_next"])).is_not_equal("hall")


func test_the_view_stays_plain_data_with_the_upgrade() -> void:
	_host.engine.progress = _owning(&"wagon_lantern")
	var view := _host.snapshot(BABY)
	assert_dict(HllSaveCodec.plain_data(view)).is_equal(view)
	assert_str(HllNetCodec.check_event({"views": {"ana": view}})).is_empty()


func test_the_upgrade_is_not_part_of_the_household_save() -> void:
	_host.engine.progress = _owning(&"wagon_lantern")
	var saved: Variant = HllSaveCodec.plain_data(_host.engine.to_dict())
	var again := HllHouseHost.new(func() -> int: return 0)
	assert_str(again.setup(7, [BABY])).is_empty()
	assert_str(again.restore(saved, _host.engine.ledger.to_dict())).is_empty()
	assert_bool(again.engine.has_function(&"night_sight")).is_false()
