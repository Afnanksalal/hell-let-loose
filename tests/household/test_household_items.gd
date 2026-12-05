extends GdUnitTestSuite
## Household items live in one HllItemLedger. These tests cover the layout, the missing
## item check and the single-baby scene's flags, which now go through a ledger as well.


func test_the_layout_builds_for_one_to_six_babies() -> void:
	for count in range(1, 7):
		var babies: Array[StringName] = []
		for n in range(count):
			babies.append(StringName("baby_%d" % n))
		var built := HllHouseItems.build(babies)
		assert_str(built["problem"]).is_empty()
		var ledger: HllItemLedger = built["ledger"]
		assert_array(ledger.check_invariants()).is_empty()
		for baby in babies:
			assert_bool(ledger.has_item(HllHouseItems.blanket_of(baby))).is_true()


func test_a_bad_party_is_reported_not_built() -> void:
	var twice: Array[StringName] = [&"a", &"a"]
	assert_str(HllHouseItems.build(twice)["problem"]).is_not_empty()
	var bad: Array[StringName] = [&"Not Valid"]
	assert_str(HllHouseItems.build(bad)["problem"]).is_not_empty()


func test_drop_spots_are_the_floor_the_stash_and_the_babys_own_crib() -> void:
	assert_bool(HllHouseItems.is_drop_spot(&"nursery_floor", &"ana")).is_true()
	assert_bool(HllHouseItems.is_drop_spot(&"baby_stash", &"ana")).is_true()
	assert_bool(HllHouseItems.is_drop_spot(&"crib_ana", &"ana")).is_true()
	assert_bool(HllHouseItems.is_drop_spot(&"crib_bo", &"ana")).is_false()
	assert_bool(HllHouseItems.is_drop_spot(&"cookie_jar", &"ana")).is_false()


func test_missing_lists_only_noticed_kinds_away_from_home() -> void:
	var built := HllHouseItems.build([&"ana"] as Array[StringName])
	var ledger: HllItemLedger = built["ledger"]
	assert_dict(HllHouseItems.missing(ledger)).is_empty()
	ledger.pick_up(&"ana", &"flashlight", 10.0, &"r1")
	ledger.pick_up(&"ana", &"blanket_ana", 10.0, &"r2")
	var missing := HllHouseItems.missing(ledger)
	assert_int(missing.size()).is_equal(1)
	assert_str(missing[&"flashlight"]).is_equal("nursery")
	ledger.put_down(&"ana", &"flashlight", &"nursery_shelf", &"r4")
	assert_dict(HllHouseItems.missing(ledger)).is_empty()


# --- the single-baby scene ---------------------------------------------------------------


func test_scene_flashlight_goes_through_the_ledger_once() -> void:
	var state := CampaignState.new()
	var first := HllHouseItems.interact(&"flashlight", state)
	assert_bool(first["ok"]).is_true()
	assert_bool(state.has_flag(&"has_flashlight")).is_true()
	var again := HllHouseItems.interact(&"flashlight", state)
	assert_bool(again["ok"]).is_false()
	assert_str(again["line"]).contains("already")


func test_scene_cookie_jar_never_runs_dry_and_pockets_a_cookie() -> void:
	var state := CampaignState.new()
	for i in range(5):
		assert_bool(HllHouseItems.interact(&"cookie_jar", state)["ok"]).is_true()
	assert_int(state.get_q(&"cookies_eaten")).is_equal(5)
	assert_bool(state.has_flag(HllHouseholdRules.Q_COOKIE_POCKET)).is_true()


func test_scene_dog_takes_the_pocket_cookie_and_only_once() -> void:
	var state := CampaignState.new()
	assert_bool(HllHouseItems.interact(&"dog", state)["ok"]).is_false()
	HllHouseItems.interact(&"cookie_jar", state)
	assert_bool(HllHouseItems.interact(&"dog", state)["ok"]).is_true()
	assert_bool(state.has_flag(&"dog_friend")).is_true()
	assert_bool(state.has_flag(HllHouseholdRules.Q_COOKIE_POCKET)).is_false()
	assert_bool(HllHouseItems.interact(&"dog", state)["ok"]).is_false()


func test_scene_vase_breaks_once_and_the_rules_add_the_suspicion() -> void:
	var state := CampaignState.new()
	assert_bool(HllHouseholdRules.apply_interaction(&"vase", state)["ok"]).is_true()
	assert_bool(HllHouseholdRules.apply_interaction(&"vase", state)["ok"]).is_false()
	assert_float(float(state.get_q(&"suspicion"))).is_equal(HllHouseholdRules.VASE_SUSPICION)


func test_scene_unknown_interactions_do_nothing() -> void:
	var state := CampaignState.new()
	var result := HllHouseItems.interact(&"wardrobe", state)
	assert_bool(result["ok"]).is_false()
	assert_dict(state.qualities).is_empty()
