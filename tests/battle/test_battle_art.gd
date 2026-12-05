extends GdUnitTestSuite
## The battle art paths resolve and every file the battle draws exists.


func test_each_enemy_maps_to_its_stage() -> void:
	assert_str(HllBattleArt.stage_path(&"sock_monster")).ends_with("battle_nursery.svg")
	assert_str(HllBattleArt.stage_path(&"dust_bunny_king")).ends_with("battle_nursery.svg")
	assert_str(HllBattleArt.stage_path(&"haunted_mobile")).ends_with("battle_hallway.svg")
	assert_str(HllBattleArt.stage_path(&"closet_shadow")).ends_with("battle_closet.svg")


func test_every_pose_file_exists() -> void:
	for pose in HllBattleArt.BABY_POSES:
		for layer in ["body", "onesie", "face"]:
			assert_bool(FileAccess.file_exists(HllBattleArt.baby_path(layer, pose))).is_true()
	for id in [&"sock_monster", &"dust_bunny_king", &"haunted_mobile", &"closet_shadow"]:
		for pose in HllBattleArt.ENEMY_POSES:
			assert_bool(FileAccess.file_exists(HllBattleArt.enemy_path(id, pose))).is_true()


func test_lane_and_grade_art_exists() -> void:
	for dir in HllBattleArt.DIRS:
		for art in ["arrow_%s", "note_%s", "receptor_%s_pressed"]:
			assert_bool(FileAccess.file_exists(HllBattleArt.ui_path(art % dir))).is_true()
	for grade in HllBattleArt.GRADES:
		assert_bool(FileAccess.file_exists(HllBattleArt.ui_path("grade_%s" % grade))).is_true()


func test_stage_poses_follow_hp_and_finale() -> void:
	var stage: HllBattleStage = auto_free(HllBattleStage.new())
	var enemy := HllBattleData.enemy(&"sock_monster")
	var seats := HllBattleParty.participants(HllBattle.DEMO_PARTY, CampaignState.new(), null)
	var engine := HllBattleEngine.new()
	(
		assert_str(
			String(
				engine.setup(
					1,
					seats,
					enemy,
					HllBattleData.all_moves(),
					HllBattleData.statuses(),
					HllBattleData.combos()
				)
			)
		)
		. is_empty()
	)
	var state := HllBattleView.build(engine)
	stage.setup(state, enemy, HllBattleData.statuses(), {})
	assert_str(String(stage.pose_for(&"ana"))).is_equal("idle")
	stage.set_pose(&"ana", &"attack", 1.0)
	assert_str(String(stage.pose_for(&"ana"))).is_equal("attack")
	state["actors"][&"bo"]["hp"] = 0
	assert_str(String(stage.pose_for(&"bo"))).is_equal("ko")
	state["actors"][&"sock_monster"]["hp"] = 0
	assert_str(String(stage.pose_for(&"sock_monster"))).is_equal("defeated")
	stage.finale = &"won"
	state["actors"][&"bo"]["hp"] = 5
	assert_str(String(stage.pose_for(&"bo"))).is_equal("victory")
