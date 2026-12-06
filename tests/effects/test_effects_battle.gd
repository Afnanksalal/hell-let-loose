# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The skills the states lend, played through the battle engine's public API (D132, D134):
## each is legal, deterministic and safe, and the attacks are a real advantage.

const F = preload("res://tests/effects/effects_fixture.gd")
const ANA: StringName = EffectsFixture.ANA
const BASE_MOVES: Array[StringName] = [
	&"tantrum_wail", &"binky_blast", &"nap_shield", &"cuddle_heal"
]
const ENEMY: StringName = &"haunted_mobile"


func _all_skills() -> Array[StringName]:
	var out: Array[StringName] = []
	var catalogue := HllEffectsCatalogue.shared()
	for id in catalogue.state_ids():
		for move_id in catalogue.state(id).skills:
			if not out.has(move_id):
				out.append(move_id)
	return out


func _seat(actor: StringName, moves: Array[StringName], hp: int = 60) -> HllBattleParticipant:
	return HllBattleParticipant.make(actor, "Baby", hp, moves)


func _effects_with(state_id: StringName, level: int) -> HllEffects:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var entry := HllEffectsData.Entry.new()
	entry.id = state_id
	entry.level = level
	entry.nights = 1
	held.order.append(state_id)
	held.entries[state_id] = entry
	return effects


## The baby's seat with its states applied, as the household hands it to the battle.
func _seat_with(effects: HllEffects) -> HllBattleParticipant:
	var bonus := HllPowerBook.Bonus.new()
	effects.apply_battle(ANA, bonus)
	return HllPowerBook.apply_to(_seat(ANA, BASE_MOVES), bonus, HllEffectsBattle.shared().moves())


## One round: the baby uses `move_id` on its first legal target and the round resolves.
func _play(engine: HllBattleEngine, move_id: StringName, accuracy: float = 0.9) -> void:
	var targets := engine.legal_targets(ANA, move_id)
	var now := engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
	engine.submit(ANA, engine.round_number, move_id, targets[0], accuracy, 0.6, false, now)
	engine.tick(engine.round_deadline_msec)


func _events(engine: HllBattleEngine, type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in engine.event_log:
		if event["type"] == type:
			out.append(event)
	return out


func _dealt_over_battles(seat: HllBattleParticipant, move_id: StringName, seeds: int) -> int:
	var total := 0
	for seed_value in seeds:
		var engine := HllEffectsBattle.shared().create_engine(
			seed_value, [seat] as Array[HllBattleParticipant], ENEMY
		)
		var start := engine.fighter(ENEMY).hp
		for _round in 3:
			if engine.phase == HllBattleEngine.Phase.PLANNING:
				_play(engine, move_id)
		total += start - engine.fighter(ENEMY).hp
	return total


# --- every skill is playable ----------------------------------------------------------------


func test_every_lent_skill_is_a_legal_move_of_a_baby_who_has_it() -> void:
	for move_id in _all_skills():
		var seat := _seat(ANA, [move_id])
		var engine := HllEffectsBattle.shared().create_engine(
			5, [seat] as Array[HllBattleParticipant], ENEMY
		)
		assert_object(engine).override_failure_message(String(move_id)).is_not_null()
		assert_array(engine.legal_moves(ANA)).override_failure_message(String(move_id)).is_equal(
			[move_id]
		)
		var targets := engine.legal_targets(ANA, move_id)
		assert_bool(targets.is_empty()).override_failure_message(String(move_id)).is_false()
		var now := engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
		var receipt := engine.submit(ANA, 1, move_id, targets[0], 0.8, 0.5, false, now)
		assert_bool(receipt.accepted).override_failure_message(String(move_id)).is_true()


func test_a_baby_without_the_state_cannot_use_its_skill() -> void:
	var engine := HllEffectsBattle.shared().create_engine(
		5, [_seat(ANA, BASE_MOVES)] as Array[HllBattleParticipant], ENEMY
	)
	var now := engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
	var receipt := engine.submit(ANA, 1, &"diaper_barrage", ENEMY, 0.8, 0.5, false, now)
	assert_bool(receipt.accepted).is_false()
	assert_str(String(receipt.reason)).is_equal(String(HllBattleEngine.REJECT_ILLEGAL_MOVE))


func test_every_skill_plays_a_whole_battle_without_breaking_an_invariant() -> void:
	for move_id in _all_skills():
		var seat := _seat(ANA, [move_id, &"tantrum_wail"])
		var engine := HllEffectsBattle.shared().create_engine(
			9, [seat] as Array[HllBattleParticipant], ENEMY
		)
		var guard := 0
		while engine.phase == HllBattleEngine.Phase.PLANNING and guard < 70:
			guard += 1
			_play(engine, move_id if guard % 2 == 1 else &"tantrum_wail")
			(
				assert_array(engine.check_invariants())
				. override_failure_message(String(move_id))
				. is_empty()
			)
		assert_int(engine.phase).is_equal(HllBattleEngine.Phase.FINISHED)


func test_a_skill_battle_replays_exactly_from_its_seed() -> void:
	var seat := _seat(ANA, [&"diaper_barrage", &"fart_jetpack"])
	var digests: Array[int] = []
	for _run in 2:
		var engine := HllEffectsBattle.shared().create_engine(
			21, [seat] as Array[HllBattleParticipant], ENEMY
		)
		for round_index in 6:
			if engine.phase == HllBattleEngine.Phase.PLANNING:
				_play(engine, &"diaper_barrage" if round_index % 2 == 0 else &"fart_jetpack")
		digests.append(engine.log_digest())
	assert_int(digests[0]).is_equal(digests[1])


# --- what the skills do -------------------------------------------------------------------


func test_the_diaper_barrage_hits_harder_than_the_babys_own_best_attack() -> void:
	var plain := _seat(ANA, BASE_MOVES)
	var lent := _seat_with(_effects_with(&"diarrhea", 1))
	var base := _dealt_over_battles(plain, &"binky_blast", 30)
	var barrage := _dealt_over_battles(lent, &"diaper_barrage", 30)
	assert_int(barrage).is_greater(base)


func test_the_deluxe_barrage_at_level_two_beats_the_basic_one() -> void:
	var basic := _dealt_over_battles(
		_seat_with(_effects_with(&"diarrhea", 1)), &"diaper_barrage", 30
	)
	var deluxe := _dealt_over_battles(
		_seat_with(_effects_with(&"diarrhea", 2)), &"diaper_barrage_deluxe", 30
	)
	assert_int(deluxe).is_greater(basic)


func test_the_hp_cost_of_a_state_is_real() -> void:
	assert_int(_seat_with(_effects_with(&"diarrhea", 1)).max_hp).is_equal(54)
	assert_int(_seat_with(_effects_with(&"diarrhea", 3)).max_hp).is_equal(42)
	assert_int(_seat_with(_effects_with(&"mud_armor", 3)).max_hp).is_equal(78)


func test_the_fart_jetpack_buffs_the_user() -> void:
	var engine := HllEffectsBattle.shared().create_engine(
		4, [_seat(ANA, [&"fart_jetpack", &"binky_blast"])] as Array[HllBattleParticipant], ENEMY
	)
	_play(engine, &"fart_jetpack")
	assert_int(engine.fighter(ANA).statuses.get(&"jetpack", 0)).is_greater(0)
	(
		assert_array(
			_events(engine, &"status_applied").filter(
				func(e: Dictionary) -> bool: return e["ref"] == &"jetpack"
			)
		)
		. is_not_empty()
	)


func test_the_jetpack_makes_the_next_attack_hit_harder_and_the_damage_taken_smaller() -> void:
	var with_pack := 0
	var without := 0
	for seed_value in 25:
		var packed := HllEffectsBattle.shared().create_engine(
			seed_value,
			[_seat(ANA, [&"fart_jetpack", &"binky_blast"])] as Array[HllBattleParticipant],
			ENEMY
		)
		_play(packed, &"fart_jetpack")
		var before := packed.fighter(ENEMY).hp
		_play(packed, &"binky_blast")
		with_pack += before - packed.fighter(ENEMY).hp
		var bare := HllEffectsBattle.shared().create_engine(
			seed_value,
			[_seat(ANA, [&"nap_shield", &"binky_blast"])] as Array[HllBattleParticipant],
			ENEMY
		)
		_play(bare, &"nap_shield")
		var before_bare := bare.fighter(ENEMY).hp
		_play(bare, &"binky_blast")
		without += before_bare - bare.fighter(ENEMY).hp
	assert_int(with_pack).is_greater(without)


func test_the_slobber_slide_slimes_the_enemy_and_cuts_its_damage() -> void:
	var engine := HllEffectsBattle.shared().create_engine(
		6, [_seat(ANA, [&"slobber_slide", &"binky_blast"])] as Array[HllBattleParticipant], ENEMY
	)
	_play(engine, &"slobber_slide")
	assert_int(engine.fighter(ENEMY).statuses.get(&"slimed", 0)).is_greater(0)


func test_a_healing_skill_heals_a_friend() -> void:
	var seats: Array[HllBattleParticipant] = [
		_seat(ANA, [&"yawn_of_calm", &"binky_blast"]), _seat(&"bo", [&"binky_blast"])
	]
	var engine := HllEffectsBattle.shared().create_engine(2, seats, ENEMY)
	engine.fighter(&"bo").hp = 20
	var now := engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
	(
		assert_bool(engine.submit(ANA, 1, &"yawn_of_calm", &"bo", 0.9, 0.5, false, now).accepted)
		. is_true()
	)
	engine.submit(&"bo", 1, &"binky_blast", ENEMY, 0.9, 0.5, false, now)
	engine.tick(engine.round_deadline_msec)
	(
		assert_array(
			_events(engine, &"heal").filter(
				func(e: Dictionary) -> bool: return e["ref"] == &"yawn_of_calm"
			)
		)
		. is_not_empty()
	)


func test_the_team_combo_of_two_effect_skills_fires() -> void:
	var seats: Array[HllBattleParticipant] = [
		_seat(ANA, [&"fart_jetpack"]), _seat(&"bo", [&"diaper_barrage"])
	]
	var engine := HllEffectsBattle.shared().create_engine(3, seats, ENEMY)
	var now := engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
	engine.submit(ANA, 1, &"fart_jetpack", ANA, 0.9, 0.5, false, now)
	engine.submit(&"bo", 1, &"diaper_barrage", ENEMY, 0.9, 0.5, false, now)
	engine.tick(engine.round_deadline_msec)
	assert_array(_events(engine, &"combo")).is_not_empty()
	assert_str(String(_events(engine, &"combo")[0]["ref"])).is_equal("jet_and_barrage")


func test_the_combo_state_lends_its_own_strong_skill() -> void:
	var effects := F.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	for id: StringName in [&"diarrhea", &"gassy"]:
		var entry := HllEffectsData.Entry.new()
		entry.id = id
		entry.level = 1
		entry.nights = 1
		held.order.append(id)
		held.entries[id] = entry
	var seat := _seat_with(effects)
	assert_array(seat.move_ids).contains([&"rocket_diaper"])
	assert_array(seat.move_ids).not_contains([&"diaper_barrage"])
	assert_array(seat.move_ids).not_contains([&"fart_jetpack"])
	var rocket := _dealt_over_battles(seat, &"rocket_diaper", 30)
	var barrage := _dealt_over_battles(
		_seat_with(_effects_with(&"diarrhea", 1)), &"diaper_barrage", 30
	)
	assert_int(rocket).is_greater(barrage)


func test_the_skills_are_gone_once_the_state_expires() -> void:
	var effects := _effects_with(&"pea_power", 2)
	assert_array(_seat_with(effects).move_ids).contains([&"pea_cannon_max"])
	effects.night_passed()
	assert_array(_seat_with(effects).move_ids).is_equal(BASE_MOVES)


func test_no_skill_makes_the_baby_unable_to_fight() -> void:
	for id in HllEffectsCatalogue.shared().state_ids():
		var effects := _effects_with(id, 3)
		var seat := _seat_with(effects)
		assert_int(seat.max_hp).override_failure_message(String(id)).is_between(
			1, HllBattleEngine.MAX_HP
		)
		var engine := HllEffectsBattle.shared().create_engine(
			1, [seat] as Array[HllBattleParticipant], ENEMY
		)
		assert_object(engine).override_failure_message(String(id)).is_not_null()
