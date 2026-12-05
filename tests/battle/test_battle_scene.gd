extends GdUnitTestSuite
## Plays the real scene through its entry API until a win.

const SCENE := "res://game/scenes/battle/battle.tscn"


func test_start_plays_to_a_win_and_writes_flags() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	var battle: HllBattle = auto_free(load(SCENE).instantiate())
	add_child(battle)
	battle.start(campaign, HllBattle.DEMO_PARTY, &"sock_monster")
	battle.state["actors"][&"sock_monster"]["hp"] = 1
	await await_millis(2200)
	var menu: HllMoveMenu = battle.get_node("Menu")
	assert_bool(menu.is_open).is_true()
	assert_bool(menu.entries[3]["usable"]).is_false()
	assert_bool(menu.entries[2]["usable"]).is_true()
	menu.chosen.emit(menu.entries[2]["move"])
	await assert_signal(battle).wait_until(40000).is_emitted("finished", [true])
	assert_bool(campaign.has_flag(&"night_won")).is_true()
	assert_bool(campaign.has_flag(&"night_lost")).is_false()
