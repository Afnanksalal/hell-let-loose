extends GdUnitTestSuite
## Plays the real scene through its entry API: menu, charts, engine rounds.

const SCENE := "res://game/scenes/battle/battle.tscn"


func _battle(campaign: CampaignState, options: Dictionary = {}) -> HllBattle:
	var battle: HllBattle = auto_free(load(SCENE).instantiate())
	add_child(battle)
	battle.start(campaign, HllBattle.DEMO_PARTY, &"sock_monster", options)
	return battle


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


## Waits for `who`'s menu, then picks card `index` like a player.
func _pick(battle: HllBattle, who: String, index: int) -> void:
	var menu: HllMoveMenu = battle.get_node("Menu")
	assert_bool(await _until(func() -> bool: return menu.is_open and menu.title == who)).is_true()
	var entry: Dictionary = menu.entries[index]
	menu.close()
	menu.picked.emit(entry)


func test_start_plays_to_a_win_and_writes_flags() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	var battle := _battle(campaign)
	battle.engine.fighter(&"sock_monster").hp = 0
	await await_millis(2200)
	var menu: HllMoveMenu = battle.get_node("Menu")
	assert_bool(menu.is_open).is_true()
	assert_bool(menu.entries[3]["usable"]).is_false()
	assert_bool(menu.entries[2]["usable"]).is_true()
	await _pick(battle, "Ana", 2)
	await _pick(battle, "Bo", 0)
	await assert_signal(battle).wait_until(60000).is_emitted("finished", [true])
	assert_bool(campaign.has_flag(&"night_won")).is_true()
	assert_bool(campaign.has_flag(&"night_lost")).is_false()
	assert_str(String(battle.engine.outcome)).is_equal("won")
	assert_dict(battle.engine.take_outcome_state()).is_empty()


func test_the_stage_shows_the_intent_guard_and_party_state() -> void:
	var battle := _battle(CampaignState.new())
	await await_millis(2200)
	var stage: HllBattleStage = battle.get_node("World/Stage")
	assert_str(stage.intent_text).is_not_empty()
	assert_str(stage.intent_text).is_equal(
		HllBattleView.intent_text(battle.state, battle.enemy, HllContent.locale())
	)
	assert_bool(stage.state["guarded"]).is_true()
	assert_array(stage.state["order"]).is_equal([&"ana", &"bo", &"sock_monster"])


func test_forgotten_moves_never_reach_the_engine() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	var battle := _battle(campaign)
	assert_array(battle.engine.legal_moves(&"ana")).not_contains([&"nap_shield"])
	assert_array(battle.engine.legal_moves(&"ana")).contains([&"binky_blast"])


func test_the_memory_decides_which_cards_are_greyed_out() -> void:
	var campaign := CampaignState.new()
	var memory := HllMemory.new()
	memory.learn(&"binky_blast", campaign, 0.05)
	var battle := _battle(campaign, {"memory": memory})
	await await_millis(2200)
	var menu: HllMoveMenu = battle.get_node("Menu")
	assert_bool(menu.entries[2]["usable"]).is_false()
	assert_bool(menu.entries[0]["usable"]).is_true()


func test_a_bad_enemy_ends_the_battle_without_touching_the_campaign() -> void:
	var campaign := CampaignState.new()
	var battle: HllBattle = auto_free(load(SCENE).instantiate())
	add_child(battle)
	battle.start(campaign, HllBattle.DEMO_PARTY, &"no_such_enemy")
	await assert_signal(battle).wait_until(5000).is_emitted("finished", [false])
	assert_str(String(battle.setup_error)).is_equal("bad_enemy")
	assert_bool(campaign.has_flag(&"night_lost")).is_false()
	assert_bool(campaign.has_flag(&"night_won")).is_false()


func test_combo_revive_and_guard_events_give_feedback() -> void:
	var battle := _battle(CampaignState.new())
	await await_millis(300)
	var stage: HllBattleStage = battle.get_node("World/Stage")
	var combo: Array[Dictionary] = [
		{"type": &"combo", "actor": &"ana", "target": &"bo", "amount": 0, "ref": &"wail_and_bomb"},
	]
	battle._show_events(combo)
	var texts: Array[String] = []
	for popup in stage._popups:
		texts.append(popup["text"])
	assert_array(texts).contains(["TEAM COMBO!", "Wail and Bomb"])
	stage._popups.clear()
	var broken: Array[Dictionary] = [
		{
			"type": &"guard_broken",
			"actor": &"ana",
			"target": &"sock_monster",
			"amount": 2,
			"ref": &"wet_chomp"
		},
	]
	battle._show_events(broken)
	assert_str(stage._popups[0]["text"]).is_equal("GUARD BROKEN!")
	stage._popups.clear()
	var revive: Array[Dictionary] = [
		{
			"type": &"revived",
			"actor": &"ana",
			"target": &"bo",
			"amount": 32,
			"ref": &"bottle_ana_0"
		},
	]
	battle._show_events(revive)
	assert_str(stage._popups[0]["text"]).is_equal("BACK UP! +32")
