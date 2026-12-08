extends GdUnitTestSuite
## How life reaches the engines (D225 to D227): the household reads the stage rules and the
## elders' help, the battle takes diaper bombs, the elders' mending and a mentor's hand, the
## story selector takes the story tokens' directives, and the unlocks and the sticker stand
## live in the campaign.

const F := preload("res://tests/battle/battle_fixture.gd")


func _life(stage: int, help: float, state: CampaignState = null) -> HllLifeEffects:
	var effects := HllLifeEffects.load_default()
	effects.refresh(
		state if state != null else CampaignState.new(),
		HllStageCatalogue.load_default(),
		stage,
		help,
		0
	)
	return effects


# --- battle -------------------------------------------------------------------------------


func test_diaper_bombs_hit_the_enemy_at_the_start_of_every_round() -> void:
	var engine := F.engine(3, 2)
	var state := CampaignState.new()
	state.set_q(&"life_until_milk_rush", 5)
	engine.life = _life(0, 0.0, state)
	assert_int(engine.life.bomb_damage).is_greater(0)
	var boss := engine.fighter(engine.enemy_id)
	var before := boss.hp
	engine.tick(engine.round_deadline_msec)
	var bombs := engine.event_log.filter(
		func(e: Dictionary) -> bool: return e["type"] == &"diaper_bomb"
	)
	assert_int(bombs.size()).is_equal(1)
	assert_int(int(bombs[0]["amount"])).is_equal(engine.life.bomb_damage)
	assert_int(boss.hp).is_less(before)


func test_present_elders_mend_the_hurt_fighters_each_round() -> void:
	var engine := F.engine(4, 1)
	engine.life = _life(0, 1.0)
	var baby := engine.fighter(&"baby_0")
	baby.hp = 100
	engine.tick(engine.round_deadline_msec)
	var mended := engine.event_log.filter(
		func(e: Dictionary) -> bool: return e["type"] == &"elder_help"
	)
	assert_int(mended.size()).is_equal(1)
	assert_int(int(mended[0]["amount"])).is_equal(
		maxi(1, roundi(baby.max_hp * engine.life.heal_share))
	)


func test_a_battle_without_life_plays_exactly_as_before() -> void:
	var plain := F.engine(9, 2)
	var quiet := F.engine(9, 2)
	# A baby stage with no rule started and no elder present changes nothing.
	quiet.life = _life(0, 0.0)
	for engine in [plain, quiet]:
		engine.tick(engine.round_deadline_msec)
	assert_int(quiet.log_digest()).is_equal(plain.log_digest())


func test_a_mentor_can_heal_shield_distract_and_soften_the_foe() -> void:
	var engine := F.engine(5, 2)
	var baby := engine.fighter(&"baby_1")
	baby.hp = 10
	assert_bool(engine.mentor_help(&"heal", 9, &"gran")).is_true()
	assert_int(baby.hp).is_equal(19)
	assert_bool(engine.mentor_help(&"shield", 10, &"gran")).is_true()
	assert_float(engine.ward).is_equal(0.5)
	assert_bool(engine.mentor_help(&"distract", 4, &"gran")).is_true()
	assert_bool(engine.intent.staggered).is_true()
	var boss := engine.fighter(engine.enemy_id)
	boss.hp = 5
	assert_bool(engine.mentor_help(&"damage", 12, &"gran")).is_true()
	# A mentor softens the foe but never takes the last hit from the babies.
	assert_int(boss.hp).is_equal(1)
	assert_int(engine.phase).is_equal(HllBattleEngine.Phase.PLANNING)
	var helps := engine.event_log.filter(
		func(e: Dictionary) -> bool: return e["type"] == &"mentor_help"
	)
	assert_int(helps.size()).is_equal(4)


func test_a_shield_takes_part_of_the_next_enemy_hit_and_is_then_used_up() -> void:
	var guarded := F.engine(6, 1)
	var open := F.engine(6, 1)
	guarded.mentor_help(&"shield", 10, &"gran")
	for engine in [guarded, open]:
		engine.tick(engine.round_deadline_msec)
	var lost_guarded := 900 - guarded.fighter(&"baby_0").hp
	var lost_open := 900 - open.fighter(&"baby_0").hp
	assert_int(lost_guarded).is_less_equal(lost_open)
	assert_float(guarded.ward).is_equal(0.0)


func test_bad_mentor_help_is_refused_and_changes_nothing() -> void:
	var engine := F.engine(7, 2)
	var before := engine.event_log.size()
	assert_bool(engine.mentor_help(&"fireworks", 5, &"gran")).is_false()
	assert_bool(engine.mentor_help(&"heal", 0, &"gran")).is_false()
	assert_bool(engine.mentor_help(&"heal", 100000, &"gran")).is_false()
	engine.fighter(engine.enemy_id).hp = 0
	engine.tick(engine.round_deadline_msec)
	assert_bool(engine.mentor_help(&"heal", 5, &"gran")).is_false()
	(
		assert_int(
			(
				engine
				. event_log
				. filter(func(e: Dictionary) -> bool: return e["type"] == &"mentor_help")
				. size()
			)
		)
		. is_equal(0)
	)
	assert_int(engine.event_log.size()).is_greater_equal(before)


# --- household ---------------------------------------------------------------------------


func test_the_household_reads_the_stage_rules_and_the_elders() -> void:
	var babies: Array[StringName] = [&"ana"]
	var plain := HllHouseholdEngine.new()
	var home := HllHouseholdEngine.new()
	for engine in [plain, home]:
		assert_str(engine.setup(7, HllHouseholdTuning.load_default(), babies)).is_empty()
	home.life = _life(1, 0.0)
	home.life.suspicion_scale = 1.5
	plain._raise(&"noise_cry", 1.0, HllHouseholdResult.new())
	home._raise(&"noise_cry", 1.0, HllHouseholdResult.new())
	assert_float(home.suspicion.value).is_greater(plain.suspicion.value)
	home.life.tier_shift = 1
	var shifted := home.tier()
	home.life.tier_shift = 0
	assert_int(shifted).is_equal(mini(home.tier() + 1, home.tuning.tier_count() - 1))


# --- story -------------------------------------------------------------------------------


func _story() -> HllStoryEngine:
	var state := CampaignState.new()
	state.rng_seed = 11
	var engine := HllStoryEngine.new(HllContent.shared(), state)
	engine.tokens = HllStoryTokens.new(HllSocialData.load_default())
	return engine


func test_a_forced_storylet_plays_next_and_the_directive_is_taken() -> void:
	var engine := _story()
	var pool := engine.selector.eligible(engine.state, Phase.Id.DAY)
	assert_int(pool.size()).is_greater(1)
	var wanted := pool[pool.size() - 1]
	assert_bool(engine.tokens.set_force(wanted.id, 0).ok()).is_true()
	var offer := engine.begin_phase(Phase.Id.DAY)
	assert_str(String(offer.storylet.id)).is_equal(String(wanted.id))
	assert_dict(engine.tokens.peek_directive()).is_empty()


func test_a_directive_for_another_phase_waits() -> void:
	var engine := _story()
	var night := engine.selector.eligible(engine.state, Phase.Id.NIGHT)
	assert_bool(engine.tokens.set_force(night[0].id, 0).ok()).is_true()
	engine.begin_phase(Phase.Id.DAY)
	assert_dict(engine.tokens.peek_directive()).is_not_empty()


func test_a_reroll_draws_a_different_scene() -> void:
	var engine := _story()
	var first := engine.begin_phase(Phase.Id.DAY)
	assert_bool(first.has_story()).is_true()
	assert_bool(engine.tokens.set_reroll(first.storylet.id, 0).ok()).is_true()
	var again := engine.reroll(Phase.Id.DAY)
	assert_object(again).is_not_null()
	assert_str(String(again.storylet.id)).is_not_equal(String(first.storylet.id))
	assert_dict(engine.tokens.peek_directive()).is_empty()
	assert_object(engine.reroll(Phase.Id.NIGHT)).is_null()


# --- unlocks and the sticker stand ---------------------------------------------------------


func test_the_life_systems_share_the_campaign_unlock_list_and_novelty_history() -> void:
	var unlocks := HllUnlocks.new()
	var novelty := HllNovelty.new()
	var life := HllLifeFront.new()
	life.begin(CampaignState.new(), HllCampaignProgress.new(), 1, {}, unlocks, novelty)
	assert_bool(life.unlocks == unlocks).is_true()
	assert_bool(life.social.unlocks == unlocks).is_true()
	assert_bool(life.social.lines.novelty == novelty).is_true()
	assert_bool(life.item_host.grants.generator.unlocks == unlocks).is_true()
	assert_bool(life.item_host.grants.generator.novelty == novelty).is_true()
	var alone := HllLifeFront.new()
	alone.begin(CampaignState.new(), HllCampaignProgress.new(), 1, {})
	assert_bool(alone.unlocks == unlocks).is_false()
	assert_bool(alone.unlocks.is_unlocked(&"")).is_true()
	assert_bool(alone.unlocks.is_unlocked(&"room_attic")).is_false()


func test_the_sticker_stand_is_the_same_everywhere_and_changes_by_day() -> void:
	var unlocks := HllUnlocks.new()
	var today := HllStickerOffers.today(5, 3, 0, unlocks)
	assert_int(today.size()).is_equal(HllStickerOffers.PER_DAY)
	assert_array(HllStickerOffers.today(5, 3, 0, unlocks)).is_equal(today)
	var days: Dictionary = {}
	for day in 10:
		days[str(HllStickerOffers.today(5, day, 0, unlocks))] = true
	assert_int(days.size()).is_greater(1)
	for id in today:
		assert_int(HllStickerOffers.price_of(id)).is_greater(0)
	var owned := func(id: StringName) -> bool: return id == today[0]
	assert_array(HllStickerOffers.today(5, 3, 0, unlocks, owned)).not_contains([today[0]])
	assert_int(HllStickerOffers.price_of(&"no_such_hat")).is_equal(0)
