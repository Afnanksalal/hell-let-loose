extends GdUnitTestSuite
## The battle stage draws its fighters from rigs and plays the anim the fight calls for: idle,
## the telegraphed surge, the open weak point, a phase change, a hit, a move, a knock-out.


func _stage(looks: Dictionary = {}) -> HllBattleStage:
	var stage: HllBattleStage = auto_free(HllBattleStage.new())
	add_child(stage)
	var enemy := HllBattleData.enemy(&"sock_monster")
	var seats := HllBattleParty.participants(HllBattleDemo.PARTY, CampaignState.new(), null)
	var engine := HllBattleEngine.new()
	engine.setup(
		1, seats, enemy, HllBattleData.all_moves(), HllBattleData.statuses(), HllBattleData.combos()
	)
	stage.setup(HllBattleView.build(engine), enemy, HllBattleData.statuses(), looks)
	return stage


func test_every_fighter_gets_a_rig() -> void:
	var stage := _stage()
	assert_object(stage.enemy_actor()).is_not_null()
	assert_str(String(stage.enemy_actor().char_id)).is_equal("mismatched_sock_monster")
	for id: StringName in [&"ana", &"bo"]:
		assert_object(stage.baby_view(id)).is_not_null()
		assert_bool(stage.baby_view(id).uses_rig()).is_true()


func test_a_baby_is_drawn_from_the_rig_of_its_age() -> void:
	for age in HllRigLibrary.AGES:
		var stage := _stage({&"ana": {"age": age}, &"bo": {"age": age}})
		assert_str(String(stage.baby_view(&"ana").age)).is_equal(String(age))
		assert_bool(stage.baby_view(&"ana").uses_rig()).is_true()


func test_the_enemy_idles_telegraphs_opens_up_and_changes_phase() -> void:
	var stage := _stage()
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("battle_idle")
	stage.state["intent"] = {"kind": HllBattleIntent.Kind.SURGE, "staggered": false}
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("telegraph")
	stage.state["intent"] = {"kind": HllBattleIntent.Kind.SURGE, "staggered": true}
	stage.state["guard_open_rounds"] = 2
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("weak_open")
	stage.state["guard_open_rounds"] = 0
	stage.state["intent"] = {"kind": HllBattleIntent.Kind.ATTACK}
	stage.set_foe_view({"phase": 1, "exposed": false})
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("phase_2")
	stage.sync_actors(10.0)
	assert_str(String(stage.enemy_anim())).is_equal("battle_idle_p2")


func test_a_move_hit_and_knock_out_play_their_anims() -> void:
	var stage := _stage()
	stage.set_pose(&"sock_monster", &"attack", 0.9, &"no_such_move")
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("attack")
	stage.set_pose(&"sock_monster", &"hurt", 0.5)
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("hurt")
	stage.set_pose(&"ana", &"attack", 0.9)
	stage.sync_actors(0.0)
	assert_str(String(stage.baby_view(&"ana").rig().anim_name)).is_equal("attack")
	stage.state["actors"][&"bo"]["hp"] = 0
	stage.sync_actors(0.0)
	assert_str(String(stage.baby_view(&"bo").rig().anim_name)).is_equal("ko")


func test_a_beaten_enemy_plays_ko() -> void:
	var stage := _stage()
	stage.state["actors"][&"sock_monster"]["hp"] = 0
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal("ko")


func test_a_boss_plays_the_anim_of_the_move_it_used() -> void:
	var stage := _stage()
	var rig := stage.enemy_actor().rig
	var named := ""
	for clip: StringName in rig.data.anims:
		if String(clip).begins_with("attack_"):
			named = String(clip)
			break
	assert_str(named).is_not_empty()
	stage.set_pose(&"sock_monster", &"attack", 0.9, StringName(named.trim_prefix("attack_")))
	stage.sync_actors(0.0)
	assert_str(String(stage.enemy_anim())).is_equal(named)


func test_a_called_mentor_steps_in_and_leaves() -> void:
	var stage := _stage()
	stage.show_mentor(&"gossip_granny", 1.0)
	assert_object(stage.mentor_actor()).is_not_null()
	stage.sync_actors(0.5)
	assert_object(stage.mentor_actor()).is_not_null()
	stage.sync_actors(1.0)
	assert_object(stage.mentor_actor()).is_null()
	stage.show_mentor(&"nobody", 1.0)
	assert_object(stage.mentor_actor()).is_null()


func test_a_generated_minion_is_drawn_from_the_minion_rig() -> void:
	var enemy := HllEnemy.new()
	enemy.id = &"minion_00c0ffee"
	enemy.parts = PackedStringArray(
		["body_teddy", "trait_gooey", "ability_honk_of_doom", "weak_diaper_bomb", "quirk_hoarder"]
	)
	assert_str(String(HllBattleArt.enemy_art(enemy))).is_equal("minions")
	var actor: HllRigActor = auto_free(
		HllMinionRig.create(enemy.parts, HllBattleStage.ENEMY_HEIGHT)
	)
	assert_object(actor).is_not_null()
	assert_bool(actor.has_anim(&"weak_open")).is_true()
