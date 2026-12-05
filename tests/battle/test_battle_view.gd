extends GdUnitTestSuite
## The plain-value view of an engine and the localized intent text.


func _engine() -> HllBattleEngine:
	return HllBattleFixture.engine(11, 2)


func test_view_lists_party_then_enemy_with_state() -> void:
	var engine := _engine()
	var view := HllBattleView.build(engine)
	assert_array(view["order"]).is_equal([&"baby_0", &"baby_1", &"sock_monster"])
	var boss: Dictionary = view["actors"][&"sock_monster"]
	assert_str(String(boss["side"])).is_equal("enemy")
	assert_int(boss["hp"]).is_equal(engine.fighter(&"sock_monster").hp)
	assert_bool(view["guarded"]).is_true()
	assert_int(view["round"]).is_equal(1)
	assert_bool(view["actors"][&"baby_0"]["downed"]).is_false()


func test_view_shows_downed_statuses_and_guard_changes() -> void:
	var engine := _engine()
	var member := engine.fighter(&"baby_1")
	member.hp = 0
	member.downed = true
	member.downed_rounds = 2
	var view := HllBattleView.build(engine)
	assert_bool(view["actors"][&"baby_1"]["downed"]).is_true()
	assert_int(view["actors"][&"baby_1"]["downed_rounds"]).is_equal(2)


func test_view_is_a_copy_not_the_live_state() -> void:
	var engine := _engine()
	var view := HllBattleView.build(engine)
	view["actors"][&"baby_0"]["hp"] = 1
	view["actors"][&"baby_0"]["statuses"][&"sticky"] = 3
	assert_int(engine.fighter(&"baby_0").hp).is_equal(900)
	assert_dict(engine.fighter(&"baby_0").statuses).is_empty()


func test_attack_intent_names_the_move_and_the_target() -> void:
	var engine := _engine()
	var enemy := HllBattleData.enemy(&"sock_monster")
	var view := HllBattleView.build(engine)
	var text := HllBattleView.intent_text(view, enemy, HllContent.locale())
	var move := engine.move_data(engine.intent.move_id)
	assert_str(text).is_equal(
		"%s on %s" % [move.display_name, engine.fighter(engine.intent.target_id).display_name]
	)


func test_surge_intent_uses_the_enemy_surge_name_and_stagger_changes_it() -> void:
	var engine := _engine()
	var enemy := HllBattleData.enemy(&"sock_monster")
	for _i in 2:
		HllBattleFixture.expire(engine)
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)
	var view := HllBattleView.build(engine)
	assert_str(HllBattleView.intent_text(view, enemy, HllContent.locale())).is_equal(
		"Static Surge: hits everyone. A team combo staggers it."
	)
	view["intent"]["staggered"] = true
	assert_str(HllBattleView.intent_text(view, enemy, HllContent.locale())).is_equal(
		"Static Surge is staggered"
	)


func test_a_translation_changes_the_label() -> void:
	var engine := _engine()
	var enemy := HllBattleData.enemy(&"sock_monster")
	var view := HllBattleView.build(engine)
	var move := engine.move_data(engine.intent.move_id)
	var french := HllLocale.new()
	var strings := {
		"battle.intent.attack": "%s sur %s",
		HllRegistry.loc_key(HllContent.KIND_MOVE, move.id, "name"): "Chaussette",
	}
	assert_str(french.set_strings(&"fr", strings)).is_empty()
	var target := engine.fighter(engine.intent.target_id).display_name
	assert_str(HllBattleView.intent_text(view, enemy, french)).is_equal(
		"Chaussette sur %s" % target
	)


func test_an_empty_catalogue_falls_back_to_the_authored_english() -> void:
	var engine := _engine()
	var enemy := HllBattleData.enemy(&"sock_monster")
	var view := HllBattleView.build(engine)
	var move := engine.move_data(engine.intent.move_id)
	var target := engine.fighter(engine.intent.target_id).display_name
	assert_str(HllBattleView.intent_text(view, enemy, HllLocale.new())).is_equal(
		"%s on %s" % [move.display_name, target]
	)


func test_a_move_on_the_enemy_itself_reads_as_self() -> void:
	var enemy := HllBattleData.enemy(&"sock_monster")
	var view := HllBattleView.build(_engine())
	view["intent"] = {
		"kind": HllBattleIntent.Kind.ATTACK,
		"move": &"sock_slam",
		"target": enemy.id,
		"staggered": false,
	}
	assert_str(HllBattleView.intent_text(view, enemy, HllContent.locale())).is_equal(
		"Sock Slam on itself"
	)


func test_no_intent_gives_no_text() -> void:
	var enemy := HllBattleData.enemy(&"sock_monster")
	assert_str(HllBattleView.intent_text({}, enemy, HllContent.locale())).is_empty()
	assert_str(HllBattleView.intent_text({"intent": {}}, enemy, HllContent.locale())).is_empty()
	(
		assert_str(
			HllBattleView.intent_text(HllBattleView.build(_engine()), null, HllContent.locale())
		)
		. is_empty()
	)


func test_every_ui_text_is_in_the_shipped_catalogue() -> void:
	for key: String in HllContent.UI_TEXTS:
		assert_bool(HllContent.locale().has(key)).is_true()
		assert_str(HllContent.ui_text(key)).is_equal(HllContent.UI_TEXTS[key])
