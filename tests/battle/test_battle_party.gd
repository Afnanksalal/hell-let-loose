extends GdUnitTestSuite
## Party entries become engine seats with forgotten moves filtered out.


func _member(moves: Array[StringName]) -> Dictionary:
	return {"id": &"ana", "name": "Ana", "max_hp": 70, "moves": moves}


func test_forgotten_moves_are_not_in_the_seat() -> void:
	var campaign := CampaignState.new()
	var memory := HllMemory.new()
	memory.learn(&"nap_shield", campaign, 0.05)
	memory.learn(&"binky_blast", campaign, 0.9)
	var member := _member([&"binky_blast", &"nap_shield", &"diaper_bomb"])
	var seat := HllBattleParty.participant(member, campaign, memory)
	assert_array(seat.move_ids).is_equal([&"binky_blast", &"diaper_bomb"])
	assert_int(seat.max_hp).is_equal(70)
	assert_str(String(seat.id)).is_equal("ana")


func test_the_engine_never_offers_a_forgotten_move() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	var seats := HllBattleParty.participants(HllBattle.DEMO_PARTY, campaign, null)
	var engine := HllBattleEngine.create_default(3, seats, &"sock_monster")
	assert_array(engine.legal_moves(&"ana")).not_contains([&"nap_shield"])
	var receipt := engine.submit(
		&"ana", 1, &"nap_shield", &"ana", 0.0, 0.0, false, engine.round_started_msec
	)
	assert_str(String(receipt.reason)).is_equal("illegal_move")


func test_a_baby_that_forgot_everything_can_still_wail() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_binky_blast", 0.0)
	campaign.set_q(&"mem_nap_shield", 0.0)
	var member := _member([&"binky_blast", &"nap_shield"])
	var seat := HllBattleParty.participant(member, campaign, null)
	assert_array(seat.move_ids).is_equal([HllBattleParty.FALLBACK_MOVE])
	var cards := HllBattleParty.card_ids(member, seat)
	assert_array(cards).is_equal([&"binky_blast", &"nap_shield", HllBattleParty.FALLBACK_MOVE])


func test_cards_list_forgotten_moves_too() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.0)
	var member := _member([&"binky_blast", &"nap_shield"])
	var seat := HllBattleParty.participant(member, campaign, null)
	assert_array(HllBattleParty.card_ids(member, seat)).is_equal([&"binky_blast", &"nap_shield"])


func test_an_entry_without_moves_gets_the_fallback_and_default_name() -> void:
	var seat := HllBattleParty.participant({"id": &"cy"}, CampaignState.new(), null)
	assert_array(seat.move_ids).is_equal([HllBattleParty.FALLBACK_MOVE])
	assert_str(seat.display_name).is_equal("cy")
	assert_int(seat.max_hp).is_equal(60)
