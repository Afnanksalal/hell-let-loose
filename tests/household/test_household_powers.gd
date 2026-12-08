# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## Behavior-to-power rules (issues #4 and #27): discovery, duration, stacking, reset, slots,
## surviving the sunset, and a real advantage in the battle engine.

const ANA: StringName = HouseholdFixture.ANA
const BO: StringName = HouseholdFixture.BO
const BASE_MOVES: Array[StringName] = [
	&"tantrum_wail", &"binky_blast", &"nap_shield", &"cuddle_heal"
]


func _eat_cookie(fx: HouseholdFixture, actor: StringName) -> HllHouseholdResult:
	var cookie := fx.take_cookie(actor)
	return fx.send_full(actor, &"kitchen", fx.req("eat", String(cookie)))


func _feed_dog(fx: HouseholdFixture, actor: StringName) -> HllHouseholdResult:
	var cookie := fx.take_cookie(actor)
	return fx.send_full(actor, &"hall", fx.req("feed_dog", String(cookie)))


func _types(result: HllHouseholdResult) -> Array[String]:
	var out: Array[String] = []
	for event in result.events:
		out.append(String(event["type"]))
	return out


# --- discovery ----------------------------------------------------------------------


func test_a_power_is_unknown_until_its_behavior_is_done_and_hinted_before() -> void:
	var fx := HouseholdFixture.new()
	var hints := fx.engine.powers.hints()
	assert_int(hints.size()).is_equal(3)
	assert_str(hints[0]["hint"]).is_not_empty()
	assert_bool(fx.engine.powers.is_discovered(&"sugar_rush")).is_false()
	var answer := _eat_cookie(fx, ANA)
	assert_bool(answer.ok()).is_true()
	assert_array(_types(answer)).contains(["power_discovered", "power_gained"])
	assert_bool(fx.engine.powers.is_discovered(&"sugar_rush")).is_true()
	assert_int(fx.engine.powers.hints().size()).is_equal(2)


func test_acquisition_is_visible_with_effect_and_cost() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	var active := fx.engine.powers.active(ANA)
	assert_int(active.size()).is_equal(1)
	assert_str(active[0]["name"]).is_equal("Sugar Rush")
	assert_str(active[0]["effect"]).contains("Teething Chomp")
	assert_str(active[0]["cost"]).contains("6 max hp")
	assert_int(active[0]["nights"]).is_equal(1)


func test_discovery_is_shared_but_powers_belong_to_the_baby_who_earned_them() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	assert_int(fx.engine.powers.active(BO).size()).is_equal(0)
	var second := _eat_cookie(fx, BO)
	assert_array(_types(second)).contains(["power_gained"])
	assert_array(_types(second)).not_contains(["power_discovered"])
	assert_int(fx.engine.powers.active(BO).size()).is_equal(1)


# --- duration, stacking ---------------------------------------------------------------


func test_a_refreshing_power_does_not_stack() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	var again := _eat_cookie(fx, ANA)
	assert_array(_types(again)).contains(["power_refreshed"])
	assert_int(fx.engine.powers.nights_left(ANA, &"sugar_rush")).is_equal(1)
	assert_int(fx.engine.powers.active(ANA).size()).is_equal(1)


func test_an_extending_power_adds_nights_up_to_its_cap() -> void:
	var fx := HouseholdFixture.new()
	_feed_dog(fx, ANA)
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(2)
	_feed_dog(fx, ANA)
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(4)
	var capped := _feed_dog(fx, ANA)
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(5)
	assert_array(_types(capped)).contains(["power_extended"])


func test_an_ignoring_power_leaves_a_running_copy_alone() -> void:
	var tuning := HllHouseholdTuning.load_default().duplicate(true) as HllHouseholdTuning
	tuning.powers[0].stacking = HllPowerDef.Stacking.IGNORE
	var book := HllPowerBook.new(tuning)
	book.add_actor(ANA)
	book.notify(ANA, &"ate_cookie")
	var again := book.notify(ANA, &"ate_cookie")
	assert_str(again[0]["type"]).is_equal("power_ignored")
	assert_int(book.nights_left(ANA, &"sugar_rush")).is_equal(1)


func test_an_unknown_behavior_or_actor_does_nothing() -> void:
	var book := HllPowerBook.new(HllHouseholdTuning.load_default())
	book.add_actor(ANA)
	assert_array(book.notify(ANA, &"juggling")).is_empty()
	assert_array(book.notify(&"stranger", &"ate_cookie")).is_empty()
	assert_int(book.nights_left(&"stranger", &"sugar_rush")).is_equal(0)


# --- slots and choice ---------------------------------------------------------------


func _three_powers(fx: HouseholdFixture) -> void:
	_eat_cookie(fx, ANA)
	_feed_dog(fx, ANA)
	fx.engine.needs_of(ANA).levels[HllHouseholdTuning.NEED_COMFORT] = 0.2
	fx.send(ANA, "take", &"nursery", "blanket_ana", 10.0)
	fx.send(ANA, "hug", &"nursery", "", 10.0)


func test_only_the_slots_go_into_the_night_and_the_baby_chooses_which() -> void:
	var fx := HouseholdFixture.new()
	_three_powers(fx)
	assert_int(fx.engine.powers.active(ANA).size()).is_equal(3)
	# Default: the first two earned.
	assert_array(fx.engine.powers.loadout(ANA)).is_equal([&"sugar_rush", &"dog_pal"])
	(
		assert_str(fx.engine.set_loadout(ANA, [&"cozy_snuggle", &"dog_pal"] as Array[StringName]))
		. is_empty()
	)
	assert_array(fx.engine.powers.loadout(ANA)).is_equal([&"cozy_snuggle", &"dog_pal"])
	var bonus := fx.engine.powers.bonus(ANA)
	assert_int(bonus.hp_delta).is_equal(14)
	assert_array(bonus.moves).is_equal([&"cuddle_heal"])


func test_a_bad_loadout_is_refused_and_changes_nothing() -> void:
	var fx := HouseholdFixture.new()
	_three_powers(fx)
	var all_three: Array[StringName] = [&"sugar_rush", &"dog_pal", &"cozy_snuggle"]
	assert_str(fx.engine.set_loadout(ANA, all_three)).contains("only 2")
	assert_str(fx.engine.set_loadout(ANA, [&"dog_pal", &"dog_pal"] as Array[StringName])).contains(
		"twice"
	)
	assert_str(fx.engine.set_loadout(ANA, [&"nonexistent"] as Array[StringName])).contains(
		"not active"
	)
	assert_str(fx.engine.set_loadout(&"stranger", [] as Array[StringName])).is_not_empty()
	assert_array(fx.engine.powers.loadout(ANA)).is_equal([&"sugar_rush", &"dog_pal"])


func test_the_loadout_locks_when_the_night_starts() -> void:
	var fx := HouseholdFixture.new()
	_three_powers(fx)
	fx.engine.set_loadout(ANA, [&"cozy_snuggle"] as Array[StringName])
	fx.go(Phase.Id.SUNSET)
	assert_str(fx.engine.set_loadout(ANA, [&"dog_pal"] as Array[StringName])).is_empty()
	assert_array(fx.engine.powers.loadout(ANA)).is_equal([&"dog_pal"])
	fx.go(Phase.Id.NIGHT)
	assert_bool(fx.engine.powers.is_locked(ANA)).is_true()
	assert_str(fx.engine.set_loadout(ANA, [&"cozy_snuggle"] as Array[StringName])).is_not_empty()
	assert_array(fx.engine.powers.bonus(ANA).power_ids).is_equal([&"dog_pal"])


# --- sunset, nights, reset -------------------------------------------------------------


func test_powers_survive_the_sunset_transition() -> void:
	var fx := HouseholdFixture.new()
	_feed_dog(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(2)
	fx.go(Phase.Id.NIGHT)
	assert_int(fx.engine.powers.bonus(ANA).hp_delta).is_equal(14)


func test_a_played_night_spends_one_night_and_the_power_expires_visibly() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	_feed_dog(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var dawn := fx.go(Phase.Id.DAWN)
	var expired := dawn.of_type(&"power_expired")
	assert_int(expired.size()).is_equal(1)
	assert_str(expired[0]["power"]).is_equal("sugar_rush")
	var used := dawn.of_type(&"power_used")
	assert_str(used[0]["power"]).is_equal("dog_pal")
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(1)
	assert_int(fx.engine.powers.nights_left(ANA, &"sugar_rush")).is_equal(0)


func test_a_power_outside_the_loadout_does_not_spend_a_night() -> void:
	var fx := HouseholdFixture.new()
	_three_powers(fx)
	fx.engine.set_loadout(ANA, [&"sugar_rush", &"dog_pal"] as Array[StringName])
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	fx.go(Phase.Id.DAWN)
	assert_int(fx.engine.powers.nights_left(ANA, &"cozy_snuggle")).is_equal(2)


func test_a_night_that_never_happens_spends_nothing_and_resets_what_it_says() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	_feed_dog(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	# Caught in bed: sunset goes straight to dawn.
	var dawn := fx.go(Phase.Id.DAWN)
	assert_bool(fx.engine.night_played).is_false()
	assert_int(dawn.of_type(&"power_reset").size()).is_equal(1)
	assert_str(dawn.of_type(&"power_reset")[0]["power"]).is_equal("sugar_rush")
	assert_int(fx.engine.powers.nights_left(ANA, &"dog_pal")).is_equal(2)
	assert_int(fx.engine.powers.nights_left(ANA, &"sugar_rush")).is_equal(0)


func test_a_detected_return_takes_the_blanket_power_away() -> void:
	var fx := HouseholdFixture.new()
	_three_powers(fx)
	fx.go(Phase.Id.SUNSET)
	for i in range(fx.tuning.climb_steps):
		fx.send(ANA, "climb", &"nursery")
		fx.wait(1)
	fx.engine.report_room(ANA, &"hall")
	fx.go(Phase.Id.NIGHT)
	fx.go(Phase.Id.DAWN)
	assert_int(fx.engine.powers.nights_left(ANA, &"cozy_snuggle")).is_equal(2)
	fx.wait(fx.tuning.dawn_seconds)
	assert_int(fx.engine.powers.nights_left(ANA, &"cozy_snuggle")).is_equal(0)


func test_restore_drops_powers_the_tuning_no_longer_has_and_clamps_nights() -> void:
	var tuning := HllHouseholdTuning.load_default()
	var book := HllPowerBook.new(tuning)
	book.add_actor(ANA)
	var problem := (
		book
		. restore(
			{
				"actors":
				{
					"ana":
					{
						"active":
						[{"id": "retired_power", "nights": 3}, {"id": "sugar_rush", "nights": 9}],
						"chosen": ["retired_power", "sugar_rush"],
						"locked": [],
					}
				},
				"discovered": ["retired_power", "sugar_rush"],
			}
		)
	)
	assert_str(problem).is_empty()
	assert_int(book.nights_left(ANA, &"sugar_rush")).is_equal(1)
	assert_bool(book.is_discovered(&"retired_power")).is_false()
	assert_array(book.loadout(ANA)).is_equal([&"sugar_rush"])


# --- battle advantage ------------------------------------------------------------------


func _seat(id: StringName, moves: Array[StringName]) -> HllBattleParticipant:
	return HllBattleParticipant.make(id, "Baby", 60, moves)


func test_the_sugar_rush_move_is_legal_in_the_battle_only_with_the_power() -> void:
	var fx := HouseholdFixture.new()
	var base := _seat(ANA, BASE_MOVES)
	var plain := HllBattleEngine.create_default(
		7, [base] as Array[HllBattleParticipant], &"sock_monster"
	)
	assert_array(plain.legal_moves(ANA)).not_contains([&"teething_chomp"])
	var rejected := plain.submit(ANA, 1, &"teething_chomp", &"sock_monster", 0.9, 0.5, false, 12000)
	assert_bool(rejected.accepted).is_false()
	assert_str(rejected.reason).is_equal(HllBattleEngine.REJECT_ILLEGAL_MOVE)
	_eat_cookie(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var boosted_seat := fx.engine.battle_participant(base, HllBattleData.all_moves())
	assert_array(boosted_seat.move_ids).contains([&"teething_chomp"])
	var boosted := HllBattleEngine.create_default(
		7, [boosted_seat] as Array[HllBattleParticipant], &"sock_monster"
	)
	assert_array(boosted.legal_moves(ANA)).contains([&"teething_chomp"])
	var accepted := boosted.submit(
		ANA, 1, &"teething_chomp", &"sock_monster", 0.9, 0.5, false, 12000
	)
	assert_bool(accepted.accepted).is_true()


func test_the_input_participant_is_not_changed() -> void:
	var fx := HouseholdFixture.new()
	_feed_dog(fx, ANA)
	var base := _seat(ANA, [&"binky_blast"])
	fx.engine.battle_participant(base, HllBattleData.all_moves())
	assert_int(base.max_hp).is_equal(60)
	assert_int(base.move_ids.size()).is_equal(1)


func test_unknown_granted_moves_and_extreme_hp_are_clamped() -> void:
	var bonus := HllPowerBook.Bonus.new()
	bonus.hp_delta = -500
	bonus.moves = [&"not_a_move", &"binky_blast"]
	var seat := _seat(ANA, [&"binky_blast"])
	var shown := HllPowerBook.apply_to(seat, bonus, HllBattleData.all_moves())
	assert_int(shown.max_hp).is_equal(1)
	assert_array(shown.move_ids).is_equal([&"binky_blast"])
	bonus.hp_delta = 100000
	assert_int(HllPowerBook.apply_to(seat, bonus, HllBattleData.all_moves()).max_hp).is_equal(
		HllBattleEngine.MAX_HP
	)


func test_the_dog_pal_hp_keeps_the_baby_fighting_longer_across_seeded_battles() -> void:
	var fx := HouseholdFixture.new()
	_feed_dog(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var plain_rounds := 0
	var boosted_rounds := 0
	var plain_dealt := 0
	var boosted_dealt := 0
	for seed_value in range(40):
		var plain := _fight(seed_value, _seat(ANA, BASE_MOVES))
		var boosted_seat := fx.engine.battle_participant(
			_seat(ANA, BASE_MOVES), HllBattleData.all_moves()
		)
		var boosted := _fight(seed_value, boosted_seat)
		plain_rounds += plain["rounds"]
		boosted_rounds += boosted["rounds"]
		plain_dealt += plain["dealt"]
		boosted_dealt += boosted["dealt"]
	assert_int(boosted_rounds).is_greater(plain_rounds)
	assert_int(boosted_dealt).is_greater(plain_dealt)


func test_the_sugar_rush_move_deals_more_damage_despite_the_hp_cost() -> void:
	var fx := HouseholdFixture.new()
	_eat_cookie(fx, ANA)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var plain_dealt := 0
	var boosted_dealt := 0
	for seed_value in range(40):
		plain_dealt += _fight(seed_value, _seat(ANA, BASE_MOVES))["dealt"]
		var boosted_seat := fx.engine.battle_participant(
			_seat(ANA, BASE_MOVES), HllBattleData.all_moves()
		)
		assert_int(boosted_seat.max_hp).is_equal(60 - 6 + fx.tuning.fed_hp_bonus)
		boosted_dealt += _fight(seed_value, boosted_seat)["dealt"]
	assert_int(boosted_dealt).is_greater(plain_dealt)


## Plays a battle against the haunted mobile with a steady player who always picks the
## strongest attack available. Returns {rounds, dealt, won}.
func _fight(seed_value: int, seat: HllBattleParticipant) -> Dictionary:
	var engine := HllBattleEngine.create_default(
		seed_value, [seat] as Array[HllBattleParticipant], &"haunted_mobile"
	)
	var enemy_max: int = engine.fighter(&"haunted_mobile").max_hp
	var guard := 0
	while engine.phase == HllBattleEngine.Phase.PLANNING and guard < 80:
		guard += 1
		var move_id := _best_attack(engine, seat.id)
		var targets := engine.legal_targets(seat.id, move_id)
		var now: int = engine.round_started_msec + HllBattleEngine.BEAT_MSEC * 20
		engine.submit(seat.id, engine.round_number, move_id, targets[0], 0.9, 0.6, false, now)
		engine.tick(engine.round_deadline_msec)
	return {
		"rounds": engine.round_number,
		"dealt": enemy_max - engine.fighter(&"haunted_mobile").hp,
		"won": engine.outcome == &"won",
	}


func _best_attack(engine: HllBattleEngine, actor: StringName) -> StringName:
	var best: StringName = &""
	var best_power := -1
	for move_id in engine.legal_moves(actor):
		var move := engine.move_data(move_id)
		if move.kind == HllMove.Kind.ATTACK and move.power > best_power:
			best = move_id
			best_power = move.power
	return best
