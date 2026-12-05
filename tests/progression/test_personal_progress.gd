extends GdUnitTestSuite
## A player's own progress: notices apply once, stickers buy cosmetics, the file survives
## damage, and the player data schema is not touched.

const PATH := "user://test_personal_progress.json"

var personal: HllPersonalProgress


func before_test() -> void:
	personal = HllPersonalProgress.new()


func after_test() -> void:
	HllSaveStore.delete(PATH)


func _notice(id: String = "g1_d1_night_battle_a1", amount: Variant = 2) -> Dictionary:
	return {"reward_id": id, "actor": "ana", "grants": {"stickers": amount}}


func test_a_notice_adds_stickers_once() -> void:
	var result := personal.apply_notice(_notice())
	assert_bool(result.ok()).is_true()
	assert_int(personal.balance(&"stickers")).is_equal(2)
	var again := personal.apply_notice(_notice())
	assert_int(again.status).is_equal(HllProgressResult.Status.DUPLICATE)
	assert_int(personal.balance(&"stickers")).is_equal(2)


func test_stickers_buy_a_cosmetic_once_and_only_when_affordable() -> void:
	assert_int(personal.buy_cosmetic(&"hat_party").status).is_equal(
		HllProgressResult.Status.INSUFFICIENT
	)
	personal.apply_notice(_notice("g1_d1_night_battle_a1", 5))
	assert_bool(personal.buy_cosmetic(&"hat_party").ok()).is_true()
	assert_int(personal.balance(&"stickers")).is_equal(2)
	assert_int(personal.buy_cosmetic(&"hat_party").status).is_equal(
		HllProgressResult.Status.ALREADY_OWNED
	)
	assert_int(personal.buy_cosmetic(&"top_hat").status).is_equal(
		HllProgressResult.Status.UNKNOWN_COSMETIC
	)
	assert_int(personal.balance(&"stickers")).is_equal(2)


func test_invalid_notices_are_refused_and_change_nothing() -> void:
	var bad: Array[Variant] = [
		null,
		"text",
		{},
		{"reward_id": "x", "grants": {"stickers": 1}},
		{"reward_id": "g1_d1_night_battle_a1"},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": 0}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": -4}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": 1.5}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": 100}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"gold": 1}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"toy_parts": 1}},
		{"reward_id": "g1_d1_night_battle_a1", "grants": {1: 1}},
	]
	var before := personal.to_dict()
	for notice in bad:
		assert_bool(personal.apply_notice(notice).ok()).is_false()
	assert_dict(personal.to_dict()).is_equal(before)
	assert_bool(personal.apply_notice(_notice()).ok()).is_true()


func test_a_campaign_resource_in_a_notice_is_not_accepted() -> void:
	var result := personal.apply_notice(
		{"reward_id": "g1_d1_night_battle_a1", "grants": {"toy_parts": 1}}
	)
	assert_int(result.status).is_equal(HllProgressResult.Status.NOT_OWNER)


func test_an_overflow_is_clipped_and_reported() -> void:
	personal.apply_notice(_notice("g1_d1_night_battle_a1", 98))
	var result := personal.apply_notice(_notice("g1_d2_night_battle_a1", 5))
	assert_bool(result.ok()).is_true()
	assert_int(personal.balance(&"stickers")).is_equal(99)
	assert_int(result.clipped[&"stickers"]).is_equal(4)


func test_mirroring_adds_cosmetics_to_the_player_data_and_removes_none() -> void:
	personal.apply_notice(_notice("g1_d1_night_battle_a1", 9))
	personal.buy_cosmetic(&"hat_party")
	personal.buy_cosmetic(&"sock_stripe")
	var player := HllPlayerData.new()
	player.unlock(&"old_favourite")
	assert_int(personal.mirror_to(player)).is_equal(2)
	assert_int(personal.mirror_to(player)).is_equal(0)
	assert_array(player.unlocked).contains_exactly([&"old_favourite", &"hat_party", &"sock_stripe"])
	assert_array(player.to_dict().keys()).contains_exactly_in_any_order(
		["name", "onesie", "skin", "unlocked"]
	)


func test_the_file_round_trips_and_a_missing_file_gives_a_new_player() -> void:
	assert_int(HllPersonalProgress.load_result(PATH).status).is_equal(HllSaveCodec.Status.MISSING)
	assert_dict(HllPersonalProgress.load_or_default(PATH).to_dict()).is_equal(
		HllPersonalProgress.new().to_dict()
	)
	personal.apply_notice(_notice("g1_d1_night_battle_a1", 5))
	personal.buy_cosmetic(&"hat_party")
	assert_int(personal.save(PATH)).is_equal(OK)
	var back := HllPersonalProgress.load_or_default(PATH)
	assert_dict(back.to_dict()).is_equal(personal.to_dict())
	assert_int(back.apply_notice(_notice("g1_d1_night_battle_a1", 5)).status).is_equal(
		HllProgressResult.Status.DUPLICATE
	)


func test_a_damaged_file_is_recovered_from_the_backup_or_replaced_by_a_new_player() -> void:
	personal.apply_notice(_notice("g1_d1_night_battle_a1", 5))
	personal.save(PATH)
	personal.apply_notice(_notice("g1_d2_night_battle_a1", 1))
	personal.save(PATH)
	HllSaveSamples.write_bytes(PATH, "{ not a save".to_utf8_buffer())
	var loaded := HllPersonalProgress.load_result(PATH)
	assert_bool(loaded.ok()).is_true()
	assert_bool(loaded.recovered).is_true()
	assert_int(HllPersonalProgress.load_or_default(PATH).balance(&"stickers")).is_equal(5)
	HllSaveStore.delete(PATH)
	HllSaveSamples.write_bytes(PATH, "{ not a save".to_utf8_buffer())
	assert_int(HllPersonalProgress.load_or_default(PATH).balance(&"stickers")).is_equal(0)


func test_a_file_with_content_the_data_does_not_know_is_not_used() -> void:
	var body := personal.to_dict()
	body["cosmetics"] = ["top_hat"]
	assert_str(HllPersonalProgress.schema_problem(body)).is_not_empty()
	body = personal.to_dict()
	body["balances"]["toy_parts"] = 1
	assert_str(HllPersonalProgress.schema_problem(body)).is_not_empty()
	body = personal.to_dict()
	body["balances"]["stickers"] = 500
	assert_str(HllPersonalProgress.schema_problem(body)).is_not_empty()
	assert_str(HllPersonalProgress.schema_problem(personal.to_dict())).is_empty()


func test_a_player_file_and_a_progress_file_are_not_taken_for_each_other() -> void:
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.encode_player())
	assert_int(HllPersonalProgress.load_result(PATH).status).is_equal(
		HllSaveCodec.Status.WRONG_KIND
	)
