extends GdUnitTestSuite
## The battle upgrade (D080): with `shockwave`, a team combo also staggers the enemy for the
## round, whatever it had planned. It is a function the engine asks the campaign's
## equipment about; the base rules and the replay of a seed stay as they were without it.

const F := preload("res://tests/battle/battle_fixture.gd")


func _owning_shockwave() -> HllCampaignProgress:
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 20
	progress.balances[&"nightmare_essence"] = 20
	assert_bool(progress.buy_upgrade(&"rattle_shockwave").ok()).is_true()
	return progress


## What the enemy itself did in `round_number`: its attacks.
func _enemy_moves(engine: HllBattleEngine, round_number: int) -> Array[Dictionary]:
	return F.events(engine, &"move_used", round_number).filter(
		func(event: Dictionary) -> bool: return event["actor"] == engine.enemy_id
	)


func _combo_round(engine: HllBattleEngine) -> void:
	F.act(engine, &"baby_0", &"tantrum_wail", &"", 1.0)
	F.act(engine, &"baby_1", &"diaper_bomb", &"", 1.0)
	assert_bool(engine.tick(engine.round_started_msec + 6000)).is_true()


func test_without_the_upgrade_a_combo_leaves_a_plain_attack_alone() -> void:
	var engine := F.engine(5, 2)
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.ATTACK)
	_combo_round(engine)
	assert_bool(F.has_event(engine, &"combo")).is_true()
	assert_bool(F.has_event(engine, &"shockwave")).is_false()
	assert_array(_enemy_moves(engine, 1)).is_not_empty()
	assert_bool(engine.has_function(&"shockwave")).is_false()


func test_with_the_upgrade_a_combo_staggers_a_plain_attack() -> void:
	var engine := F.engine(5, 2)
	engine.progress = _owning_shockwave()
	_combo_round(engine)
	assert_bool(F.has_event(engine, &"combo")).is_true()
	assert_bool(F.has_event(engine, &"shockwave")).is_true()
	assert_bool(F.has_event(engine, &"enemy_staggered")).is_true()
	assert_array(_enemy_moves(engine, 1)).is_empty()


func test_the_stagger_lasts_one_round() -> void:
	var engine := F.engine(5, 2)
	engine.progress = _owning_shockwave()
	_combo_round(engine)
	assert_int(engine.round_number).is_equal(2)
	assert_bool(engine.intent.staggered).is_false()
	F.expire(engine)
	assert_array(_enemy_moves(engine, 2)).is_not_empty()


func test_with_the_upgrade_a_surge_is_staggered_once() -> void:
	var engine := F.engine(5, 2)
	engine.progress = _owning_shockwave()
	F.expire(engine)
	F.expire(engine)
	assert_int(engine.intent.kind).is_equal(HllBattleIntent.Kind.SURGE)
	_combo_round(engine)
	assert_int(F.events(engine, &"surge_staggered").size()).is_equal(1)
	assert_bool(F.has_event(engine, &"shockwave")).is_false()
	assert_bool(F.has_event(engine, &"surge")).is_false()


func test_no_combo_means_no_shockwave() -> void:
	var engine := F.engine(5, 2)
	engine.progress = _owning_shockwave()
	F.act(engine, &"baby_0", &"binky_blast", &"", 1.0)
	F.expire(engine)
	assert_bool(F.has_event(engine, &"shockwave")).is_false()
	assert_array(_enemy_moves(engine, 1)).is_not_empty()


func test_other_upgrades_do_not_stagger() -> void:
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 20
	assert_bool(progress.buy_upgrade(&"wagon_hitch").ok()).is_true()
	var engine := F.engine(5, 2)
	engine.progress = progress
	_combo_round(engine)
	assert_bool(F.has_event(engine, &"shockwave")).is_false()


func test_the_same_seed_and_upgrades_replay_the_same_log() -> void:
	var first := F.engine(9, 2)
	first.progress = _owning_shockwave()
	_combo_round(first)
	var second := F.engine(9, 2)
	second.progress = _owning_shockwave()
	_combo_round(second)
	assert_int(first.log_digest()).is_equal(second.log_digest())
	var plain := F.engine(9, 2)
	_combo_round(plain)
	assert_int(plain.log_digest()).is_not_equal(first.log_digest())
