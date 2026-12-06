# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The campaign section `effects` (D139): schema, default, round trip, recovery and fuzzing.
## A failure names the seed; replay it with HLL_FUZZ_SEED=<seed> (HLL_FUZZ_ITERATIONS for more).

const F = preload("res://tests/effects/effects_fixture.gd")
const ANA: StringName = EffectsFixture.ANA
const BO: StringName = EffectsFixture.BO


## Effects with a few nights of history behind them.
func _played() -> HllEffects:
	var effects := F.shipped([ANA, BO])
	for day in 12:
		F.tally(effects, ANA, &"drank_milk", 4)
		F.tally(effects, BO, &"ate_cookie", 3)
		F.tally(effects, BO, &"hugged_dog", 2)
		effects.settle(77, day + 1)
		if day % 3 != 2:
			effects.night_passed()
	F.tally(effects, ANA, &"napped", 1)
	return effects


func _round_trip(saved: Dictionary) -> Variant:
	return JSON.parse_string(JSON.stringify(saved))


# --- schema and default -----------------------------------------------------------------


func test_the_default_section_fits_the_schema_and_restores() -> void:
	var section := HllEffectsData.default_section()
	assert_str(HllSchema.validate(section, HllEffectsData.schema())).is_empty()
	var effects := HllEffects.new()
	assert_str(effects.restore(section)).is_empty()
	assert_array(effects.actors()).is_empty()
	assert_int(HllEffectsData.SAVE_VERSION).is_equal(1)
	assert_str(HllEffectsData.SECTION).is_equal("effects")


func test_a_new_game_has_a_valid_section() -> void:
	var effects := F.shipped([ANA, BO])
	assert_str(HllSchema.validate(effects.to_dict(), HllEffectsData.schema())).is_empty()
	assert_array(effects.to_dict()["actors"].keys()).contains_exactly_in_any_order(["ana", "bo"])


func test_a_played_game_fits_the_schema() -> void:
	assert_str(HllSchema.validate(_played().to_dict(), HllEffectsData.schema())).is_empty()


# --- round trip -------------------------------------------------------------------------


func test_a_save_restores_exactly() -> void:
	var effects := _played()
	var saved := effects.to_dict()
	var copy := HllEffects.from_dict(saved)
	assert_object(copy).is_not_null()
	assert_dict(copy.to_dict()).is_equal(saved)
	assert_array(copy.explain(ANA)).is_equal(effects.explain(ANA))
	assert_array(copy.skills(ANA)).is_equal(effects.skills(ANA))


func test_a_save_survives_json() -> void:
	var effects := _played()
	var copy := HllEffects.from_dict(_round_trip(effects.to_dict()))
	assert_object(copy).is_not_null()
	assert_dict(copy.to_dict()).is_equal(effects.to_dict())


func test_a_restored_game_plays_on_like_the_original() -> void:
	var effects := _played()
	var copy := HllEffects.from_dict(_round_trip(effects.to_dict()))
	for day in 10:
		F.tally(effects, ANA, &"drank_milk", 4)
		F.tally(copy, ANA, &"drank_milk", 4)
		assert_array(copy.settle(5, 50 + day).events).is_equal(effects.settle(5, 50 + day).events)
		effects.night_passed()
		copy.night_passed()
	assert_dict(copy.to_dict()).is_equal(effects.to_dict())


func test_the_saved_babies_must_be_the_expected_ones() -> void:
	var saved := _played().to_dict()
	var effects := HllEffects.new()
	assert_str(effects.restore(saved, [ANA, BO] as Array[StringName])).is_empty()
	var other := HllEffects.new()
	assert_str(other.restore(saved, [ANA] as Array[StringName])).is_not_empty()
	assert_str(other.restore(saved, [ANA, &"cy"] as Array[StringName])).is_not_empty()
	assert_array(other.actors()).is_empty()
	assert_object(HllEffects.from_dict(saved, null, [ANA] as Array[StringName])).is_null()


# --- bad input --------------------------------------------------------------------------


func test_a_section_that_is_not_a_dictionary_is_refused() -> void:
	var effects := _played()
	var before := effects.to_dict()
	for bad: Variant in [null, 5, "text", [], 1.5, true]:
		assert_str(effects.restore(bad)).is_not_empty()
	assert_dict(effects.to_dict()).is_equal(before)


func test_a_section_with_a_wrong_field_is_refused_and_nothing_changes() -> void:
	var effects := _played()
	var before := effects.to_dict()
	var cases: Array[Callable] = [
		func(d: Dictionary) -> void: d.erase("settles"),
		func(d: Dictionary) -> void: d["settles"] = -1,
		func(d: Dictionary) -> void: d["settles"] = "many",
		func(d: Dictionary) -> void: d["extra"] = 1,
		func(d: Dictionary) -> void: d["actors"]["ana"]["states"] = "none",
		func(d: Dictionary) -> void:
			d["actors"]["Bad Name"] = {"states": [], "tally": {}, "picks": {}},
		func(d: Dictionary) -> void: d["actors"]["ana"]["tally"]["drank_milk"] = 9999.0,
		func(d: Dictionary) -> void: d["actors"]["ana"]["tally"]["drank_milk"] = -1.0,
		func(d: Dictionary) -> void: d["discovered_rules"] = ["Not An Id"],
		func(d: Dictionary) -> void: d["seen"] = {"p": [-1]},
		func(d: Dictionary) -> void: d["version"] = 0,
	]
	for index in cases.size():
		var saved := before.duplicate(true)
		cases[index].call(saved)
		(
			assert_str(effects.restore(saved))
			. override_failure_message("case %d" % index)
			. is_not_empty()
		)
		assert_dict(effects.to_dict()).override_failure_message("case %d" % index).is_equal(before)


func test_too_many_babies_or_states_are_refused() -> void:
	var saved := HllEffectsData.default_section()
	for i in HllEffectsData.MAX_ACTORS + 1:
		saved["actors"]["baby_%d" % i] = {"states": [], "tally": {}, "picks": {}}
	assert_str(HllEffects.new().restore(saved)).is_not_empty()
	var crowded := HllEffectsData.default_section()
	var states: Array = []
	for i in HllEffectsData.MAX_ACTIVE + 1:
		states.append({"id": "diarrhea", "level": 1, "nights": 1, "cause": "", "amount": 0.0})
	crowded["actors"]["ana"] = {"states": states, "tally": {}, "picks": {}}
	assert_str(HllEffects.new().restore(crowded)).is_not_empty()


func test_unknown_ids_are_dropped_and_numbers_are_clamped() -> void:
	var saved := HllEffectsData.default_section()
	saved["actors"]["ana"] = {
		"states":
		[
			{"id": "retired_state", "level": 1, "nights": 1, "cause": "", "amount": 0.0},
			{"id": "diarrhea", "level": 3, "nights": 5, "cause": "retired_rule", "amount": 4.0},
			{"id": "diarrhea", "level": 1, "nights": 1, "cause": "", "amount": 0.0},
			{"id": "turbo_toot", "level": 1, "nights": 1, "cause": "", "amount": 0.0},
			{"id": "pea_power", "level": 2, "nights": 3, "cause": "pea_feast", "amount": 3.0},
		],
		"tally": {"retired_activity": 3.0, "drank_milk": 2.0},
		"picks": {"retired_rule": ["diarrhea"], "milk_marathon": ["diarrhea", "retired_state"]},
	}
	saved["discovered_rules"] = ["retired_rule", "milk_marathon", "milk_marathon"]
	saved["discovered_states"] = ["retired_state", "diarrhea"]
	var effects := HllEffects.new()
	assert_str(effects.restore(saved)).is_empty()
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	assert_array(held.order).is_equal([&"diarrhea", &"pea_power"])
	var diarrhea: HllEffectsData.Entry = held.entries[&"diarrhea"]
	assert_int(diarrhea.level).is_equal(3)
	assert_int(diarrhea.nights).is_equal(2)
	assert_str(String(diarrhea.cause)).is_equal("")
	assert_dict(held.tally).is_equal({&"drank_milk": 2.0})
	assert_array(held.picks.keys()).is_equal([&"milk_marathon"])
	assert_array(held.picks[&"milk_marathon"]).is_equal([&"diarrhea"])
	assert_array(effects.data.discovered_rules).is_equal([&"milk_marathon"])
	assert_array(effects.data.discovered_states).is_equal([&"diarrhea"])


func test_restoring_replaces_the_old_state() -> void:
	var effects := _played()
	assert_str(effects.restore(HllEffectsData.default_section())).is_empty()
	assert_array(effects.actors()).is_empty()
	assert_int(effects.data.settles).is_equal(0)
	assert_array(effects.data.discovered_rules).is_empty()


func test_a_section_can_be_restored_after_a_refusal() -> void:
	var effects := HllEffects.new()
	assert_str(effects.restore({"nonsense": true})).is_not_empty()
	assert_str(effects.restore(_played().to_dict())).is_empty()
	assert_array(effects.actors()).is_equal([ANA, BO])


# --- fuzz ---------------------------------------------------------------------------------


func test_mutated_saves_are_refused_or_leave_a_consistent_game() -> void:
	var base_seed := HllFuzz.env_seed(515)
	var count := HllFuzz.env_iterations(150)
	var rng := HllTestRng.new(base_seed)
	var good: Variant = _round_trip(_played().to_dict())
	for iteration in count:
		var label := "seed %d iteration %d" % [base_seed, iteration]
		var damaged: Variant = HllFuzz.mutate_variant(rng, good, 0.12)
		var effects := _played()
		var before := effects.to_dict()
		var problem := effects.restore(damaged)
		if not problem.is_empty():
			assert_dict(effects.to_dict()).override_failure_message(label).is_equal(before)
			continue
		var now := effects.to_dict()
		(
			assert_str(HllSchema.validate(now, HllEffectsData.schema()))
			. override_failure_message(label)
			. is_empty()
		)
		for actor in effects.actors():
			var held: HllEffectsData.Held = effects.data.actors[actor]
			for id in held.order:
				var def := effects.catalogue.state(id)
				assert_int(held.entries[id].level).override_failure_message(label).is_between(
					1, def.max_level
				)
				assert_int(held.entries[id].nights).override_failure_message(label).is_between(
					1, def.max_nights
				)
		effects.settle(1, 1)
		effects.night_passed()


func test_random_garbage_is_always_refused() -> void:
	var base_seed := HllFuzz.env_seed(808)
	var rng := HllTestRng.new(base_seed)
	var effects := _played()
	var before := effects.to_dict()
	for iteration in HllFuzz.env_iterations(200):
		var garbage: Variant = HllFuzz.random_variant(rng)
		(
			assert_str(effects.restore(garbage))
			. override_failure_message("seed %d iteration %d" % [base_seed, iteration])
			. is_not_empty()
		)
	assert_dict(effects.to_dict()).is_equal(before)
	assert_str(effects.restore(HllFuzz.deeply_nested_json(40))).is_not_empty()
