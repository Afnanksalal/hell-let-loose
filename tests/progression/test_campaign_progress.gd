extends GdUnitTestSuite
## Campaign rewards and upgrades: every reward id pays once, a failed mission never takes
## anything away, an upgrade adds a function, and a refusal changes nothing.

const NIGHT: StringName = &"night_battle"

var progress: HllCampaignProgress


func before_test() -> void:
	progress = HllCampaignProgress.new()


func _id(day: int = 1, attempt: int = 1) -> String:
	return HllProgressData.make_reward_id(1, day, NIGHT, attempt)


func _party() -> Array[StringName]:
	return [&"ana", &"bo"]


func test_a_won_night_pays_the_table_and_marks_the_id_paid() -> void:
	var result := progress.award(_id(), NIGHT, &"won", _party())
	assert_bool(result.ok()).is_true()
	assert_int(progress.balance(&"toy_parts")).is_equal(3)
	assert_int(progress.balance(&"nightmare_essence")).is_equal(1)
	assert_bool(progress.has_claimed(_id())).is_true()
	assert_int(result.granted[&"toy_parts"]).is_equal(3)


func test_the_personal_part_leaves_as_one_notice_per_actor() -> void:
	var result := progress.award(_id(), NIGHT, &"won", _party())
	assert_int(result.notices.size()).is_equal(2)
	assert_dict(result.notices[0]["grants"]).is_equal({"stickers": 1})
	assert_str(result.notices[1]["actor"]).is_equal("bo")
	assert_bool(progress.balances.has(&"stickers")).is_false()


func test_the_same_reward_id_never_pays_twice() -> void:
	progress.award(_id(), NIGHT, &"won", _party())
	var before := progress.to_dict()
	for i in 5:
		var again := progress.award(_id(), NIGHT, &"won", _party())
		assert_int(again.status).is_equal(HllProgressResult.Status.DUPLICATE)
		assert_bool(again.duplicate).is_true()
		assert_dict(again.granted).is_empty()
	assert_dict(progress.to_dict()).is_equal(before)


func test_the_first_outcome_for_an_id_is_the_one_that_counts() -> void:
	progress.award(_id(), NIGHT, &"lost", _party())
	var again := progress.award(_id(), NIGHT, &"won", _party())
	assert_int(again.status).is_equal(HllProgressResult.Status.DUPLICATE)
	assert_int(progress.balance(&"toy_parts")).is_equal(1)
	assert_int(progress.balance(&"nightmare_essence")).is_equal(0)


func test_a_failed_mission_pays_its_small_share_and_takes_nothing() -> void:
	progress.award(_id(1), NIGHT, &"won", _party())
	progress.award(_id(5), NIGHT, &"won", _party())
	assert_bool(progress.buy_upgrade(&"wagon_hitch").ok()).is_true()
	var parts := progress.balance(&"toy_parts")
	var upgrades := progress.upgrades.duplicate()
	var lost := progress.award(_id(2), NIGHT, &"lost", _party())
	assert_bool(lost.ok()).is_true()
	assert_int(progress.balance(&"toy_parts")).is_equal(parts + 1)
	assert_array(progress.upgrades).is_equal(upgrades)
	assert_array(lost.notices).is_empty()


func test_an_abandoned_mission_pays_nothing_but_is_still_settled_once() -> void:
	var first := progress.award(_id(), NIGHT, &"abandoned", _party())
	assert_bool(first.ok()).is_true()
	assert_dict(first.granted).is_empty()
	assert_bool(progress.has_claimed(_id())).is_true()
	assert_int(progress.award(_id(), NIGHT, &"won", _party()).status).is_equal(
		HllProgressResult.Status.DUPLICATE
	)


func test_a_retry_of_a_failed_mission_is_a_new_attempt_and_pays_its_own_reward() -> void:
	progress.award(_id(3, 1), NIGHT, &"lost", _party())
	var retry := progress.award(_id(3, 2), NIGHT, &"won", _party())
	assert_bool(retry.ok()).is_true()
	assert_int(progress.balance(&"toy_parts")).is_equal(4)


func test_unknown_ids_missions_outcomes_and_actors_are_refused_without_change() -> void:
	var before := progress.to_dict()
	assert_int(progress.award("nope", NIGHT, &"won", _party()).status).is_equal(
		HllProgressResult.Status.INVALID
	)
	assert_int(progress.award(_id(), &"mystery", &"won", _party()).status).is_equal(
		HllProgressResult.Status.UNKNOWN_MISSION
	)
	assert_int(progress.award(_id(), NIGHT, &"draw", _party()).status).is_equal(
		HllProgressResult.Status.UNKNOWN_OUTCOME
	)
	var twice: Array[StringName] = [&"ana", &"ana"]
	assert_int(progress.award(_id(), NIGHT, &"won", twice).status).is_equal(
		HllProgressResult.Status.INVALID
	)
	var bad: Array[StringName] = [&"Ana!"]
	assert_int(progress.award(_id(), NIGHT, &"won", bad).status).is_equal(
		HllProgressResult.Status.INVALID
	)
	assert_dict(progress.to_dict()).is_equal(before)
	assert_bool(progress.award(_id(), NIGHT, &"won", _party()).ok()).is_true()


func test_a_balance_stops_at_its_cap_and_the_overflow_is_reported() -> void:
	for day in 40:
		progress.award(_id(day + 1), NIGHT, &"won", _party())
	assert_int(progress.balance(&"toy_parts")).is_equal(99)
	assert_int(progress.balance(&"nightmare_essence")).is_equal(20)
	var last := progress.award(_id(99), NIGHT, &"won", _party())
	assert_bool(last.ok()).is_true()
	assert_int(last.clipped[&"toy_parts"]).is_equal(3)
	assert_bool(progress.has_claimed(_id(99))).is_true()


func test_the_ledger_refuses_new_rewards_when_full_and_keeps_every_paid_id() -> void:
	for i in HllCampaignProgress.MAX_CLAIMS:
		progress.claimed.append("g1_d%d_x_a1" % i)
	progress._claimed_set["g1_d0_x_a1"] = true
	var full := progress.award(_id(), NIGHT, &"won", _party())
	assert_int(full.status).is_equal(HllProgressResult.Status.LEDGER_FULL)
	assert_int(progress.claimed.size()).is_equal(HllCampaignProgress.MAX_CLAIMS)


# --- upgrades -----------------------------------------------------------------------


func _fund(day: int, times: int) -> void:
	for i in times:
		progress.award(_id(day + i), NIGHT, &"won", _party())


func test_an_upgrade_costs_resources_and_adds_a_function() -> void:
	_fund(1, 2)
	assert_bool(progress.has_function(&"carry_extra")).is_false()
	var bought := progress.buy_upgrade(&"wagon_hitch")
	assert_bool(bought.ok()).is_true()
	assert_int(progress.balance(&"toy_parts")).is_equal(2)
	assert_bool(progress.has_function(&"carry_extra")).is_true()
	assert_array(progress.functions()).contains_exactly([&"carry_extra"])


func test_buying_twice_is_refused_and_charges_once() -> void:
	_fund(1, 3)
	progress.buy_upgrade(&"wagon_hitch")
	var parts := progress.balance(&"toy_parts")
	assert_int(progress.buy_upgrade(&"wagon_hitch").status).is_equal(
		HllProgressResult.Status.ALREADY_OWNED
	)
	assert_int(progress.balance(&"toy_parts")).is_equal(parts)


func test_an_upgrade_needs_its_requirement_and_enough_of_every_resource() -> void:
	_fund(1, 5)
	assert_int(progress.buy_upgrade(&"wagon_lantern").status).is_equal(
		HllProgressResult.Status.MISSING_REQUIREMENT
	)
	progress.buy_upgrade(&"wagon_hitch")
	var before := progress.to_dict()
	progress.balances[&"nightmare_essence"] = 2
	before = progress.to_dict()
	assert_int(progress.buy_upgrade(&"wagon_lantern").status).is_equal(
		HllProgressResult.Status.INSUFFICIENT
	)
	assert_dict(progress.to_dict()).is_equal(before)


func test_an_unknown_upgrade_is_refused() -> void:
	assert_int(progress.buy_upgrade(&"jetpack").status).is_equal(
		HllProgressResult.Status.UNKNOWN_UPGRADE
	)


# --- save -----------------------------------------------------------------------------


func test_the_state_round_trips_through_its_dictionary_and_schema() -> void:
	_fund(1, 4)
	progress.buy_upgrade(&"wagon_hitch")
	var saved := HllSaveCodec.revive(HllSaveCodec.plain_data(progress.to_dict())) as Dictionary
	assert_str(HllCampaignProgress.problem_with(saved)).is_empty()
	var back := HllCampaignProgress.from_dict(saved)
	assert_dict(back.to_dict()).is_equal(progress.to_dict())
	assert_bool(back.has_claimed(_id(1))).is_true()
	assert_int(back.award(_id(1), NIGHT, &"won", _party()).status).is_equal(
		HllProgressResult.Status.DUPLICATE
	)


func test_a_saved_section_with_bad_content_is_refused() -> void:
	var base := HllCampaignProgress.empty_dict()
	var cases: Array[Dictionary] = []
	var over := base.duplicate(true)
	over["balances"]["toy_parts"] = 100
	cases.append(over)
	var personal := base.duplicate(true)
	personal["balances"]["stickers"] = 1
	cases.append(personal)
	var unknown := base.duplicate(true)
	unknown["upgrades"] = ["jetpack"]
	cases.append(unknown)
	var twice := base.duplicate(true)
	twice["upgrades"] = ["wagon_hitch", "wagon_hitch"]
	cases.append(twice)
	var paid_twice := base.duplicate(true)
	paid_twice["claimed"] = ["g1_d1_x_a1", "g1_d1_x_a1"]
	cases.append(paid_twice)
	var extra := base.duplicate(true)
	extra["bonus"] = 1
	cases.append(extra)
	for bad in cases:
		assert_str(HllCampaignProgress.problem_with(bad)).is_not_empty()


func test_the_next_generation_clears_balances_and_paid_ids_and_keeps_upgrades_on_request() -> void:
	_fund(1, 4)
	progress.buy_upgrade(&"wagon_hitch")
	progress.clear_for_next_generation(true)
	assert_int(progress.balance(&"toy_parts")).is_equal(0)
	assert_array(progress.claimed).is_empty()
	assert_bool(progress.owns_upgrade(&"wagon_hitch")).is_true()
	progress.clear_for_next_generation(false)
	assert_array(progress.upgrades).is_empty()
