extends GdUnitTestSuite
## The battle art paths resolve and every character the battle draws is a valid rig.

const OLD_ENEMIES: Array[StringName] = [&"dust_bunny_king", &"haunted_mobile", &"closet_shadow"]
const BOSSES: Array[StringName] = [
	&"mismatched_sock_monster",
	&"dust_bunny_queen",
	&"vacuum_wraith",
	&"bathtime_kraken",
	&"broccoli_lich",
	&"lullaby_banshee",
	&"mirror_baby",
	&"dentist_phantom",
]
const FIGHT_ANIMS: Array[StringName] = [&"battle_idle", &"attack", &"hurt", &"ko", &"victory"]


func test_each_enemy_maps_to_its_stage() -> void:
	assert_str(HllBattleArt.stage_path(&"sock_monster")).ends_with("battle_nursery.png")
	assert_str(HllBattleArt.stage_path(&"dust_bunny_king")).ends_with("battle_nursery.png")
	assert_str(HllBattleArt.stage_path(&"haunted_mobile")).ends_with("battle_hallway.png")
	assert_str(HllBattleArt.stage_path(&"closet_shadow")).ends_with("battle_closet.png")


func test_every_fighter_is_a_rig_with_the_fight_anims() -> void:
	for id: StringName in OLD_ENEMIES + BOSSES:
		var rig := HllRigLibrary.rig(id)
		assert_object(rig).override_failure_message(String(id)).is_not_null()
		for anim in FIGHT_ANIMS:
			(
				assert_bool(rig.anims.has(anim))
				. override_failure_message("%s %s" % [id, anim])
				. is_true()
			)
	for age in HllRigLibrary.AGES:
		var base := HllRigLibrary.base_rig(age)
		assert_object(base).override_failure_message(String(age)).is_not_null()
		for anim in FIGHT_ANIMS:
			(
				assert_bool(base.anims.has(anim))
				. override_failure_message("%s %s" % [age, anim])
				. is_true()
			)


func test_a_rig_is_chosen_by_enemy_id_look_or_parts() -> void:
	var boss := HllEnemy.new()
	boss.id = &"bathtime_kraken"
	assert_str(String(HllBattleArt.enemy_art(boss))).is_equal("bathtime_kraken")
	var minion := HllEnemy.new()
	minion.id = &"minion_00ff00ff"
	minion.parts = PackedStringArray(
		["body_sock", "trait_fuzzy", "ability_lint_lob", "weak_binky_blast", "quirk_grump"]
	)
	assert_str(String(HllBattleArt.enemy_art(minion))).is_equal("minions")
	var look := HllEnemy.new()
	look.id = &"minion_01"
	look.look = &"dust_queen"
	assert_str(String(HllBattleArt.enemy_art(look))).is_equal("dust_bunny_queen")
	assert_str(String(HllBattleArt.enemy_art(null))).is_equal("closet_shadow")


func test_lane_and_grade_art_exists() -> void:
	for dir in HllBattleArt.DIRS:
		for art in ["arrow_%s", "note_%s", "receptor_%s_pressed"]:
			assert_bool(HllHouseArt.has_art(HllBattleArt.ui_path(art % dir))).is_true()
	for grade in HllBattleArt.GRADES:
		assert_bool(HllHouseArt.has_art(HllBattleArt.ui_path("grade_%s" % grade))).is_true()


func test_stage_poses_follow_hp_and_finale() -> void:
	var stage: HllBattleStage = auto_free(HllBattleStage.new())
	var enemy := HllBattleData.enemy(&"sock_monster")
	var seats := HllBattleParty.participants(HllBattleDemo.PARTY, CampaignState.new(), null)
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
