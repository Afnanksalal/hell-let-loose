extends GdUnitTestSuite
## Damage scaling, statuses, turn order, win/lose and forgotten moves.

var _defs: Dictionary
var _enemy: HllEnemy


func before_test() -> void:
	_defs = HllBattleData.statuses()
	_enemy = HllBattleData.enemy(&"sock_monster")


func _party() -> Array:
	return [
		{"id": &"ana", "name": "Ana", "max_hp": 60},
		{"id": &"bo", "name": "Bo", "max_hp": 60},
	]


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	return rng


func test_data_loads() -> void:
	for id in HllBattleData.BABY_MOVE_IDS:
		var move := HllBattleData.move(id)
		assert_object(move).is_not_null()
		assert_array(move.chart).is_not_empty()
	assert_int(HllBattleData.ENEMY_IDS.size()).is_equal(2)
	for id in HllBattleData.ENEMY_IDS:
		assert_int(HllBattleData.enemy(id).moves.size()).is_equal(3)
	assert_int(_defs.size()).is_greater_equal(4)


func test_damage_scales_with_accuracy() -> void:
	assert_float(HllBattleResolver.damage_for(10.0, 0.0)).is_equal_approx(4.0, 0.0001)
	assert_float(HllBattleResolver.damage_for(10.0, 1.0)).is_equal_approx(15.0, 0.0001)
	assert_float(HllBattleResolver.damage_for(10.0, 0.5)).is_equal_approx(9.5, 0.0001)


func test_attack_damage_and_crit() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var move := HllBattleData.move(&"binky_blast")  # power 18
	var low := HllBattleResolver.resolve_move(state, &"ana", &"sock_monster", move, 0.0, _defs)
	var high := HllBattleResolver.resolve_move(state, &"ana", &"sock_monster", move, 1.0, _defs)
	var crit := HllBattleResolver.resolve_move(
		state, &"ana", &"sock_monster", move, 1.0, _defs, {"crit": true}
	)
	assert_int(140 - low["state"]["actors"][&"sock_monster"]["hp"]).is_equal(7)
	assert_int(140 - high["state"]["actors"][&"sock_monster"]["hp"]).is_equal(27)
	assert_int(140 - crit["state"]["actors"][&"sock_monster"]["hp"]).is_equal(41)
	assert_int(state["actors"][&"sock_monster"]["hp"]).is_equal(140)


func test_weakness_bonus() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var move := HllBattleData.move(&"spit_up_splash")  # power 20, weak
	var out := HllBattleResolver.resolve_move(state, &"ana", &"sock_monster", move, 1.0, _defs)
	assert_int(140 - out["state"]["actors"][&"sock_monster"]["hp"]).is_equal(45)


func test_defended_attack_accuracy_cuts_damage() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var move := HllBattleData.move(&"sock_slam")  # power 16
	var bad := HllBattleResolver.resolve_move(
		state, &"sock_monster", &"ana", move, 0.0, _defs, {"defended": true}
	)
	var great := HllBattleResolver.resolve_move(
		state, &"sock_monster", &"ana", move, 1.0, _defs, {"defended": true}
	)
	assert_int(60 - bad["state"]["actors"][&"ana"]["hp"]).is_equal(21)
	assert_int(60 - great["state"]["actors"][&"ana"]["hp"]).is_equal(3)


func test_status_applies_and_changes_damage() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var wail := HllBattleData.move(&"tantrum_wail")
	var out := HllBattleResolver.resolve_move(
		state, &"ana", &"sock_monster", wail, 0.8, _defs, {"rng": _rng()}
	)
	var spooked: Dictionary = out["state"]["actors"][&"sock_monster"]["statuses"]
	assert_bool(spooked.has(&"spooked")).is_true()
	var hit := HllBattleResolver.resolve_move(
		out["state"], &"ana", &"sock_monster", HllBattleData.move(&"binky_blast"), 1.0, _defs
	)
	# 18 * 1.5 * 1.4 spooked = 37.8
	assert_int(140 - hit["state"]["actors"][&"sock_monster"]["hp"]).is_equal(38)


func test_status_fizzles_on_bad_accuracy() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var wail := HllBattleData.move(&"tantrum_wail")
	var out := HllBattleResolver.resolve_move(state, &"ana", &"sock_monster", wail, 0.1, _defs)
	assert_dict(out["state"]["actors"][&"sock_monster"]["statuses"]).is_empty()


func test_status_ticks_and_expires() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	state["actors"][&"ana"]["statuses"][&"sticky"] = 2  # 4 damage per turn
	var one := HllBattleResolver.begin_turn(state, &"ana", _defs)
	assert_int(one["state"]["actors"][&"ana"]["hp"]).is_equal(56)
	assert_int(one["state"]["actors"][&"ana"]["statuses"][&"sticky"]).is_equal(1)
	var two := HllBattleResolver.begin_turn(one["state"], &"ana", _defs)
	assert_int(two["state"]["actors"][&"ana"]["hp"]).is_equal(52)
	assert_dict(two["state"]["actors"][&"ana"]["statuses"]).is_empty()
	var types: Array = two["events"].map(func(e: Dictionary) -> StringName: return e["type"])
	assert_array(types).contains([&"tick_damage", &"status_expired"])


func test_cozy_heals_each_turn_without_overhealing() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	state["actors"][&"ana"]["hp"] = 59
	state["actors"][&"ana"]["statuses"][&"cozy"] = 3
	var out := HllBattleResolver.begin_turn(state, &"ana", _defs)
	assert_int(out["state"]["actors"][&"ana"]["hp"]).is_equal(60)


func test_heal_caps_at_max_hp() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	state["actors"][&"bo"]["hp"] = 50
	var out := HllBattleResolver.resolve_move(
		state, &"ana", &"bo", HllBattleData.move(&"cuddle_heal"), 1.0, _defs
	)
	assert_int(out["state"]["actors"][&"bo"]["hp"]).is_equal(60)


func test_turn_order_party_then_enemy_skips_downed() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	var seen: Array[StringName] = []
	for i in 4:
		var step := HllBattleResolver.advance(state)
		state = step["state"]
		seen.append(step["actor_id"])
	assert_array(seen).is_equal([&"ana", &"bo", &"sock_monster", &"ana"])
	state["actors"][&"bo"]["hp"] = 0
	state["cursor"] = 0
	assert_str(HllBattleResolver.advance(state)["actor_id"]).is_equal("sock_monster")


func test_win_and_lose() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	assert_str(HllBattleResolver.outcome(state)).is_equal("")
	state["actors"][&"sock_monster"]["hp"] = 1
	var won := HllBattleResolver.resolve_move(
		state, &"ana", &"sock_monster", HllBattleData.move(&"binky_blast"), 1.0, _defs
	)
	assert_str(won["state"]["outcome"]).is_equal("won")
	assert_str(HllBattleResolver.advance(won["state"])["actor_id"]).is_equal("")
	state = HllBattleResolver.make_state(_party(), _enemy)
	state["actors"][&"ana"]["hp"] = 0
	state["actors"][&"bo"]["hp"] = 1
	var lost := HllBattleResolver.resolve_move(
		state,
		&"sock_monster",
		&"bo",
		HllBattleData.move(&"sock_slam"),
		0.0,
		_defs,
		{"defended": true}
	)
	assert_str(lost["state"]["outcome"]).is_equal("lost")


func test_forgotten_moves_are_filtered() -> void:
	var campaign := CampaignState.new()
	campaign.set_q(&"mem_nap_shield", 0.1)
	campaign.set_q(&"mem_binky_blast", 0.2)
	var moves: Array = [HllBattleData.move(&"nap_shield"), HllBattleData.move(&"binky_blast")]
	assert_bool(HllBattleResolver.is_forgotten(campaign, &"nap_shield")).is_true()
	assert_bool(HllBattleResolver.is_forgotten(campaign, &"binky_blast")).is_false()
	assert_bool(HllBattleResolver.is_forgotten(campaign, &"cuddle_heal")).is_false()
	var usable := HllBattleResolver.usable_moves(moves, campaign)
	assert_int(usable.size()).is_equal(1)
	assert_str(usable[0].id).is_equal("binky_blast")


func test_enemy_target_picks_living_baby() -> void:
	var state := HllBattleResolver.make_state(_party(), _enemy)
	state["actors"][&"ana"]["hp"] = 0
	var move := HllBattleData.move(&"sock_slam")
	assert_str(HllBattleResolver.pick_target(state, &"sock_monster", move, _rng())).is_equal("bo")
	var heal := HllBattleData.move(&"cuddle_heal")
	assert_str(HllBattleResolver.pick_target(state, &"bo", heal)).is_equal("bo")
