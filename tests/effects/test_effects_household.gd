# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The effects inside the household engine (D134, D135): the hooks that count the day, settle at
## sunset, spend nights at dawn, end states on household events and change the household.

const ANA: StringName = HouseholdFixture.ANA
const BO: StringName = HouseholdFixture.BO
const BASE_MOVES: Array[StringName] = [
	&"tantrum_wail", &"binky_blast", &"nap_shield", &"cuddle_heal"
]


func _fixture(enabled: bool = true) -> HouseholdFixture:
	var fx := HouseholdFixture.new()
	if enabled:
		assert_str(fx.engine.enable_effects()).is_empty()
	return fx


func _types(result: HllHouseholdResult) -> Array[String]:
	var out: Array[String] = []
	for event in result.events:
		out.append(String(event["type"]))
	return out


func _hold(
	fx: HouseholdFixture, actor: StringName, state_id: StringName, level: int, nights: int = 1
) -> void:
	var held: HllEffectsData.Held = fx.engine.effects.data.actors[actor]
	var entry := HllEffectsData.Entry.new()
	entry.id = state_id
	entry.level = level
	entry.nights = nights
	held.order.append(state_id)
	held.entries[state_id] = entry


func _tally(fx: HouseholdFixture, actor: StringName, activity: StringName) -> float:
	return fx.engine.effects.data.actors[actor].tally.get(activity, 0.0)


# --- turning it on ------------------------------------------------------------------------


func test_effects_are_off_until_the_host_turns_them_on() -> void:
	var fx := _fixture(false)
	assert_object(fx.engine.effects).is_null()
	var cookie := fx.take_cookie(ANA)
	fx.send_full(ANA, &"kitchen", fx.req("eat", String(cookie)))
	var sunset := fx.go(Phase.Id.SUNSET)
	assert_array(_types(sunset)).not_contains(["effect_gained"])
	for type in _types(sunset):
		assert_bool(type.begins_with("effect_")).is_false()


func test_turning_effects_on_adds_every_baby() -> void:
	var fx := _fixture()
	assert_array(fx.engine.effects.actors()).is_equal([ANA, BO])
	assert_str(fx.engine.enable_effects()).is_empty()


func test_a_new_setup_turns_effects_off_again() -> void:
	var fx := _fixture()
	assert_str(fx.engine.setup(3, fx.tuning, [ANA] as Array[StringName])).is_empty()
	assert_object(fx.engine.effects).is_null()


func test_the_household_save_is_not_changed_by_effects() -> void:
	var plain := _fixture(false)
	var with_effects := _fixture()
	assert_dict(with_effects.engine.to_dict()).is_equal(plain.engine.to_dict())
	(
		assert_str(
			HllSchema.validate(with_effects.engine.to_dict(), HllHouseholdState.save_schema())
		)
		. is_empty()
	)


func test_restoring_the_household_keeps_the_effects() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"gassy", 2)
	var saved := fx.engine.to_dict()
	var items := fx.engine.ledger.to_dict()
	assert_str(fx.engine.restore(saved, items)).is_empty()
	assert_array(fx.engine.effects.skills(ANA)).is_equal([&"fart_jetpack_max"])


# --- counting the day ----------------------------------------------------------------------


func test_eating_a_cookie_counts_two_activities() -> void:
	var fx := _fixture()
	var cookie := fx.take_cookie(ANA)
	assert_float(_tally(fx, ANA, &"raided_cookie_jar")).is_equal(1.0)
	var answer := fx.send_full(ANA, &"kitchen", fx.req("eat", String(cookie)))
	assert_bool(answer.ok()).is_true()
	assert_float(_tally(fx, ANA, &"ate_cookie")).is_equal(1.0)
	assert_float(_tally(fx, BO, &"ate_cookie")).is_equal(0.0)


func test_a_refused_request_counts_nothing() -> void:
	var fx := _fixture()
	var refused := fx.send_full(ANA, &"kitchen", fx.req("eat", "nothing_here"))
	assert_bool(refused.ok()).is_false()
	assert_float(_tally(fx, ANA, &"ate_cookie")).is_equal(0.0)


func test_a_repeated_request_id_counts_once() -> void:
	var fx := _fixture()
	var cookie := fx.take_cookie(ANA)
	var payload := fx.req("eat", String(cookie))
	fx.send_full(ANA, &"kitchen", payload)
	fx.send_full(ANA, &"kitchen", payload)
	assert_float(_tally(fx, ANA, &"ate_cookie")).is_equal(1.0)


func test_the_bottle_counts_as_milk() -> void:
	var fx := _fixture()
	assert_bool(fx.send(ANA, "feed", &"kitchen", "", 20.0).ok()).is_true()
	assert_float(_tally(fx, ANA, &"drank_milk")).is_equal(1.0)


func test_a_nap_the_dog_and_the_vase_count() -> void:
	var fx := _fixture()
	fx.send(ANA, "break_vase", &"hall", "", 20.0)
	assert_float(_tally(fx, ANA, &"broke_vase")).is_equal(1.0)
	fx.wait(20)
	assert_bool(fx.send(ANA, "nap", &"nursery", "", 10.0).ok()).is_true()
	assert_float(_tally(fx, ANA, &"napped")).is_equal(1.0)


func test_a_cry_counts_as_crying() -> void:
	var fx := _fixture()
	var cried := 0
	for second in 90:
		var result := fx.wait(1)
		for event in result.events:
			if event["type"] == &"cry":
				cried += 1
	assert_float(_tally(fx, ANA, &"cried_loudly") + _tally(fx, BO, &"cried_loudly")).is_equal(
		float(cried)
	)


func test_what_happens_at_dawn_does_not_count_toward_the_day() -> void:
	var fx := _fixture()
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	fx.go(Phase.Id.DAWN)
	assert_bool(fx.send(ANA, "take", &"nursery", "blanket_ana", 10.0).ok()).is_true()
	assert_bool(fx.send(ANA, "hug", &"nursery", "", 10.0).ok()).is_true()
	assert_float(_tally(fx, ANA, &"hugged_blanket")).is_equal(0.0)


func test_a_cure_activity_ends_the_state_during_the_day() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"snot_rocket", 1, 3)
	var result := fx.engine.effects.record(ANA, &"drank_water", 1)
	assert_int(result.of_type(&"effect_eased").size()).is_equal(1)
	assert_int(fx.engine.effects.data.actors[ANA].entries[&"snot_rocket"].nights).is_equal(2)


func test_a_cure_through_a_household_verb_is_part_of_the_answer() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"drool_slick", 1, 3)
	var cookie := fx.take_cookie(ANA)
	fx.send_full(ANA, &"hall", fx.req("feed_dog", String(cookie)))
	_hold(fx, ANA, &"cookie_crumbs", 1, 1)
	var pet := fx.send(ANA, "pet_dog", &"hall", "", 10.0)
	if pet.ok():
		assert_array(_types(pet)).contains(["effect_cured"])
		assert_bool(fx.engine.effects.data.actors[ANA].entries.has(&"cookie_crumbs")).is_false()


# --- sunset, night and dawn ----------------------------------------------------------------


func test_the_day_settles_at_sunset_into_states() -> void:
	var fx := _fixture()
	fx.engine.effects.record(ANA, &"drank_milk", 4)
	fx.engine.effects.record(ANA, &"ate_cookie", 4)
	var sunset := fx.go(Phase.Id.SUNSET)
	var types := _types(sunset)
	assert_bool(types.has("effect_gained") or types.has("effect_missed")).is_true()
	assert_dict(fx.engine.effects.data.actors[ANA].tally).is_empty()
	assert_int(fx.engine.effects.data.settles).is_equal(1)


func test_a_played_night_spends_a_night_at_dawn() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"pea_power", 1, 2)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var dawn := fx.go(Phase.Id.DAWN)
	assert_array(_types(dawn)).contains(["effect_used"])
	assert_int(fx.engine.effects.data.actors[ANA].entries[&"pea_power"].nights).is_equal(1)


func test_a_state_expires_after_its_nights() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"squeaky_clean", 1, 1)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var dawn := fx.go(Phase.Id.DAWN)
	assert_array(_types(dawn)).contains(["effect_expired"])
	assert_bool(fx.engine.effects.data.actors[ANA].entries.has(&"squeaky_clean")).is_false()


func test_a_sunset_that_ends_in_bed_spends_no_night_and_ends_listed_states() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"sugar_high", 1, 1)
	_hold(fx, ANA, &"pea_power", 1, 2)
	fx.go(Phase.Id.SUNSET)
	var dawn := fx.go(Phase.Id.DAWN)
	assert_array(_types(dawn)).contains(["effect_reset"])
	assert_bool(fx.engine.effects.data.actors[ANA].entries.has(&"sugar_high")).is_false()
	assert_int(fx.engine.effects.data.actors[ANA].entries[&"pea_power"].nights).is_equal(2)


func test_a_detected_return_ends_the_states_that_list_it() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"well_rested", 1, 3)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	fx.go(Phase.Id.DAWN)
	assert_bool(fx.engine.effects.data.actors[ANA].entries.has(&"well_rested")).is_true()
	fx.wait(fx.tuning.dawn_seconds + 5)
	fx.go(Phase.Id.RESULT)
	assert_bool(fx.engine.dawn_finished).is_true()
	var detected: bool = fx.engine.next_day.get("kind", &"") == HllHouseholdState.NEXT_DETECTED
	assert_bool(fx.engine.effects.data.actors[ANA].entries.has(&"well_rested")).is_not_equal(
		detected
	)


func test_a_full_day_cycle_keeps_the_household_consistent() -> void:
	var fx := _fixture()
	for day in 6:
		fx.engine.effects.record(ANA, &"drank_milk", 4)
		fx.engine.effects.record(BO, &"played_in_mud", 3)
		fx.idle_cycle()
		assert_array(fx.engine.check_invariants()).is_empty()
		(
			assert_str(HllSchema.validate(fx.engine.effects.to_dict(), HllEffectsData.schema()))
			. is_empty()
		)


# --- household modifiers ------------------------------------------------------------------


func test_a_muddy_baby_makes_the_parents_worry_grow_faster() -> void:
	var plain := _fixture()
	var muddy := _fixture()
	_hold(muddy, ANA, &"mud_armor", 3)
	_hold(muddy, BO, &"mud_armor", 3)
	plain.engine.report_seen(ANA)
	muddy.engine.report_seen(ANA)
	assert_float(muddy.engine.suspicion.value).is_greater(plain.engine.suspicion.value)
	assert_float(muddy.engine.suspicion.value).is_equal_approx(
		plain.engine.suspicion.value * 2.0, 0.001
	)


func test_a_squeaky_clean_baby_makes_the_parents_worry_grow_slower() -> void:
	var plain := _fixture()
	var clean := _fixture()
	_hold(clean, ANA, &"squeaky_clean", 2)
	_hold(clean, BO, &"squeaky_clean", 2)
	plain.engine.report_seen(ANA)
	clean.engine.report_seen(ANA)
	assert_float(clean.engine.suspicion.value).is_less(plain.engine.suspicion.value)


func test_relief_is_not_scaled_by_states() -> void:
	var plain := _fixture()
	var muddy := _fixture()
	_hold(muddy, ANA, &"mud_armor", 3)
	_hold(muddy, BO, &"mud_armor", 3)
	for fx in [plain, muddy]:
		fx.engine.suspicion.value = 40.0
		var result := HllHouseholdResult.new()
		fx.engine._raise(&"clean_return", 1.0, result)
	assert_float(muddy.engine.suspicion.value).is_equal(plain.engine.suspicion.value)


func test_a_state_that_drains_a_need_makes_it_fall_faster_for_that_baby_only() -> void:
	var plain := _fixture()
	var slick := _fixture()
	_hold(slick, ANA, &"drool_slick", 3)
	plain.wait(30)
	slick.wait(30)
	assert_float(slick.engine.needs_of(ANA).level(&"comfort")).is_less(
		plain.engine.needs_of(ANA).level(&"comfort")
	)
	assert_float(slick.engine.needs_of(BO).level(&"comfort")).is_equal(
		plain.engine.needs_of(BO).level(&"comfort")
	)


func test_a_state_that_slows_a_need_makes_it_last_longer() -> void:
	var plain := _fixture()
	var full := _fixture()
	_hold(full, ANA, &"cookie_crumbs", 3)
	plain.wait(30)
	full.wait(30)
	assert_float(full.engine.needs_of(ANA).level(&"hunger")).is_greater(
		plain.engine.needs_of(ANA).level(&"hunger")
	)


func test_needs_stay_in_range_under_heavy_drain() -> void:
	var fx := _fixture()
	for id: StringName in [&"overtired", &"teething_rage", &"snot_rocket", &"gremlin_mode"]:
		_hold(fx, ANA, id, 3)
	for _i in 6:
		fx.wait(60)
		assert_array(fx.engine.check_invariants()).is_empty()
	assert_float(fx.engine.needs_of(ANA).level(&"rest")).is_greater_equal(0.0)


func test_the_noise_a_baby_makes_follows_its_states() -> void:
	var loud := _fixture()
	var quiet := _fixture()
	_hold(loud, ANA, &"giggle_fit", 3)
	_hold(quiet, ANA, &"well_rested", 3)
	assert_float(loud.engine.effects.modifiers(ANA)["noise"]).is_greater(2.0)
	assert_float(quiet.engine.effects.modifiers(ANA)["noise"]).is_less(1.0)
	loud.go(Phase.Id.SUNSET)
	quiet.go(Phase.Id.SUNSET)
	var loud_noise := _noise_heard(loud, &"nursery", 0.5)
	var quiet_noise := _noise_heard(quiet, &"nursery", 0.5)
	assert_bool(loud_noise).is_true()
	assert_bool(quiet_noise).is_false()


## Whether a noise in `room` made by ANA is heard, using the household's own hook.
func _noise_heard(fx: HouseholdFixture, room: StringName, loudness: float) -> bool:
	var result := HllHouseholdResult.new()
	fx.engine._noise_source = ANA
	var heard: bool = fx.engine._noise(room, loudness, &"noise_toy", result)
	fx.engine._noise_source = &""
	return heard


# --- the battle ----------------------------------------------------------------------------


func _seat(actor: StringName) -> HllBattleParticipant:
	return HllBattleParticipant.make(actor, "Baby", 60, BASE_MOVES)


func test_states_lend_moves_and_change_hp_in_the_battle_seat() -> void:
	var fx := _fixture()
	var plain := fx.engine.battle_participant(_seat(ANA), HllEffectsBattle.shared().moves())
	_hold(fx, ANA, &"diarrhea", 2)
	var seat := fx.engine.battle_participant(_seat(ANA), HllEffectsBattle.shared().moves())
	assert_array(seat.move_ids).contains([&"diaper_barrage_deluxe"])
	assert_int(seat.max_hp).is_equal(plain.max_hp - 12)
	(
		assert_array(
			fx.engine.battle_participant(_seat(BO), HllEffectsBattle.shared().moves()).move_ids
		)
		. is_equal(BASE_MOVES)
	)


func test_the_input_seat_is_not_changed() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"pea_power", 3)
	var base := _seat(ANA)
	fx.engine.battle_participant(base, HllEffectsBattle.shared().moves())
	assert_int(base.max_hp).is_equal(60)
	assert_array(base.move_ids).is_equal(BASE_MOVES)


func test_a_move_the_battle_does_not_know_is_not_lent() -> void:
	var fx := _fixture()
	_hold(fx, ANA, &"gassy", 1)
	var known := HllEffectsBattle.shared().moves().duplicate()
	known.erase(&"fart_jetpack")
	var seat := fx.engine.battle_participant(_seat(ANA), known)
	assert_array(seat.move_ids).not_contains([&"fart_jetpack"])


func test_powers_and_states_add_up_in_the_seat() -> void:
	var fx := _fixture()
	var cookie := fx.take_cookie(ANA)
	fx.send_full(ANA, &"hall", fx.req("feed_dog", String(cookie)))
	_hold(fx, ANA, &"mud_armor", 1)
	fx.go(Phase.Id.SUNSET)
	fx.go(Phase.Id.NIGHT)
	var seat := fx.engine.battle_participant(_seat(ANA), HllEffectsBattle.shared().moves())
	assert_array(seat.move_ids).contains([&"mud_shell"])
	assert_int(seat.max_hp).is_greater(60)
