# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## Minions and boss variants built from parts: valid, deterministic, fresh, gated by
## discoveries, and playable.

const SMART := HllBossSim.Persona.SMART
const GATES: Array[StringName] = [&"room_bathroom", &"room_closet", &"room_kitchen"]


func _generator(memory: HllBossMemory = null) -> HllEnemyGenerator:
	var mem := memory if memory != null else HllBossMemory.new()
	return HllEnemyGenerator.create(HllBossNovelty.local(mem), HllBossUnlocks.local(mem))


func _open_everything(memory: HllBossMemory) -> void:
	var unlocks := HllBossUnlocks.local(memory)
	for gate in GATES:
		unlocks.grant(gate, &"test")


func _parts_of(def: HllBossDef) -> Array[String]:
	var out: Array[String] = []
	for id: Variant in def.params["parts"] as Array:
		out.append(String(id))
	return out


# --- minions ----------------------------------------------------------------------


func test_a_minion_is_a_valid_one_phase_monster_made_of_five_parts() -> void:
	var generator := _generator()
	for seed_value in 100:
		var def := generator.generate_minion(seed_value)
		assert_object(def).is_not_null()
		assert_str("\n".join(HllBossData.def_problems(def, generator.registry, false))).is_empty()
		assert_int(def.phases.size()).is_equal(1)
		assert_int(_parts_of(def).size()).is_equal(5)
		assert_bool(def.tags.has(&"generated")).is_true()
		assert_str(String(def.id)).starts_with("gen_")
		assert_str(def.display_name).contains(" the ")
		assert_bool(def.barks.has("open") and def.barks.has("defeat")).is_true()


func test_a_minion_is_built_from_the_parts_it_names() -> void:
	var generator := _generator()
	var def := generator.generate_minion(4)
	var ids := _parts_of(def)
	var body := HllBossData.part(StringName(ids[0]))
	var trait_part := HllBossData.part(StringName(ids[1]))
	var ability := HllBossData.part(StringName(ids[2]))
	var weakness := HllBossData.part(StringName(ids[3]))
	var quirk := HllBossData.part(StringName(ids[4]))
	assert_int(body.kind).is_equal(HllBossPart.Kind.BODY)
	assert_int(quirk.kind).is_equal(HllBossPart.Kind.QUIRK)
	assert_str(def.display_name).contains(trait_part.word)
	assert_str(def.display_name).contains(body.word)
	assert_str(def.display_name).contains(quirk.word)
	assert_str(String(def.phases[0].weakness)).is_equal(String(weakness.weakness_move))
	assert_str(String(def.phases[0].moves[0].move.id)).is_equal(String(ability.move.id))
	assert_str(String(def.look)).is_equal(String(body.look))
	assert_str(String(def.params["quirk_effect"])).is_equal(String(quirk.effect))
	assert_int(def.base_hp).is_equal(
		clampi(roundi(body.hp * 2.5 * trait_part.hp_mult), 10, HllEnemyGenerator.MAX_MINION_HP)
	)


func test_a_minion_does_not_change_the_shared_ability_move() -> void:
	var generator := _generator()
	for seed_value in 30:
		var def := generator.generate_minion(seed_value)
		var ability := HllBossData.part(StringName(_parts_of(def)[2]))
		assert_object(def.phases[0].moves[0].move).is_not_same(ability.move)


func test_tier_makes_a_minion_tougher() -> void:
	var one := _generator().generate_minion(7, 1)
	var three := _generator().generate_minion(7, 3)
	assert_int(three.base_hp).is_greater(one.base_hp)
	assert_int(three.phases[0].moves[0].move.power).is_greater(one.phases[0].moves[0].move.power)
	assert_int(_generator().generate_minion(7, -5).tier).is_equal(1)


func test_the_same_seed_and_history_make_the_same_minion() -> void:
	for seed_value in 20:
		var first := _generator().generate_minion(seed_value)
		var second := _generator().generate_minion(seed_value)
		assert_str(String(first.id)).is_equal(String(second.id))
		assert_str(first.display_name).is_equal(second.display_name)
		assert_int(first.base_hp).is_equal(second.base_hp)


func test_different_seeds_make_different_minions() -> void:
	var ids: Dictionary = {}
	for seed_value in 50:
		ids[_generator().generate_minion(seed_value).id] = true
	assert_int(ids.size()).is_greater(40)


func test_a_minion_fights_at_every_party_size_and_can_be_beaten() -> void:
	var generator := _generator()
	for seed_value in 12:
		var def := generator.generate_minion(seed_value)
		for size in range(1, 7):
			var report := HllBossSim.run(seed_value, def, size, SMART)
			assert_array(report.problems).is_empty()
			assert_str(String(report.outcome)).is_equal("won")


func test_a_minion_fight_is_recorded_without_flooding_the_save() -> void:
	var memory := HllBossMemory.new()
	var generator := _generator(memory)
	for seed_value in 40:
		var def := generator.generate_minion(seed_value)
		var battle := HllBossFixture.start(def, 2, seed_value, memory)
		var steps := 0
		while not battle.is_finished() and steps < HllBossSim.MAX_STEPS:
			steps += 1
			HllBossSim.step(battle, SMART)
	assert_int(memory.fights_against(&"generated")).is_equal(40)
	assert_int(memory.fights.size()).is_equal(1)
	assert_int(memory.unlocks.size()).is_equal(0)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()


# --- freshness --------------------------------------------------------------------


func test_a_hundred_minions_never_repeat_a_combination() -> void:
	var memory := HllBossMemory.new()
	_open_everything(memory)
	var generator := _generator(memory)
	var ids: Dictionary = {}
	for seed_value in 100:
		ids[generator.generate_minion(seed_value).id] = true
	assert_int(ids.size()).is_equal(100)


func test_parts_are_used_evenly_over_a_hundred_minions() -> void:
	var memory := HllBossMemory.new()
	var generator := _generator(memory)
	var uses: Dictionary = {}
	for seed_value in 100:
		for id in _parts_of(generator.generate_minion(seed_value)):
			uses[id] = int(uses.get(id, 0)) + 1
	var bodies: Array[int] = []
	for part in HllBossData.parts_of(HllBossPart.Kind.BODY):
		if part.unlock_id == &"":
			bodies.append(int(uses.get(String(part.id), 0)))
	assert_int(bodies.size()).is_equal(6)
	assert_int(bodies.min()).is_greater_equal(10)
	assert_int(bodies.max()).is_less_equal(24)


func test_a_fresh_history_is_preferred_over_a_worn_one() -> void:
	var memory := HllBossMemory.new()
	var novelty := HllBossNovelty.local(memory)
	for _i in 8:
		novelty.mark(HllEnemyGenerator.NOVELTY_PART, &"body_sock")
	var generator := _generator(memory)
	var socks := 0
	for seed_value in 40:
		if _parts_of(generator.generate_minion(seed_value)).has("body_sock"):
			socks += 1
	assert_int(socks).is_less(8)


func test_the_pool_is_larger_than_any_campaign_will_use() -> void:
	var memory := HllBossMemory.new()
	var closed := _generator(memory).pool_size()
	_open_everything(memory)
	var open := _generator(memory).pool_size()
	assert_int(closed).is_greater(5000)
	assert_int(open).is_greater(closed)


func test_the_novelty_history_stays_small_and_saveable() -> void:
	var memory := HllBossMemory.new()
	_open_everything(memory)
	var generator := _generator(memory)
	for seed_value in 300:
		generator.generate_minion(seed_value)
	assert_str(HllBossMemory.problem_with(memory.to_dict())).is_empty()
	assert_int(memory.novelty.size()).is_less_equal(HllBossMemory.MAX_ENTRIES)


# --- unlock gating ----------------------------------------------------------------


func test_locked_parts_are_never_used() -> void:
	var generator := _generator()
	var gated: Dictionary = {}
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		for part in HllBossData.parts_of(kind):
			if part.unlock_id != &"":
				gated[String(part.id)] = true
	assert_int(gated.size()).is_greater(3)
	for seed_value in 200:
		for id in _parts_of(generator.generate_minion(seed_value)):
			assert_bool(gated.has(id)).is_false()


func test_parts_appear_once_their_discovery_is_made() -> void:
	var memory := HllBossMemory.new()
	var generator := _generator(memory)
	_open_everything(memory)
	var seen: Dictionary = {}
	for seed_value in 200:
		for id in _parts_of(generator.generate_minion(seed_value)):
			seen[id] = true
	for id in ["body_duck", "body_mop", "trait_moldy", "ability_bubble_burp", "quirk_glutton"]:
		assert_bool(seen.has(id)).is_true()


func test_a_kind_with_nothing_unlocked_makes_nothing() -> void:
	var source := HllContent.shared()
	var registry := HllContent.declare()
	for id in source.ids(HllBossData.KIND_PART):
		var part := source.get_resource(HllBossData.KIND_PART, id) as HllBossPart
		if part.kind != HllBossPart.Kind.BODY:
			registry.add(
				HllBossData.KIND_PART, part, source.get_entry(HllBossData.KIND_PART, id).path
			)
	var memory := HllBossMemory.new()
	var generator := HllEnemyGenerator.create(
		HllBossNovelty.local(memory), HllBossUnlocks.local(memory), registry
	)
	assert_object(generator.generate_minion(1)).is_null()
	assert_object(generator.generate_variant(HllBossFixture.shipped(&"vacuum_wraith"), 1)).is_null()
	assert_int(generator.pool_size()).is_equal(0)


func test_an_external_unlock_source_gates_parts() -> void:
	var fake := FakeUnlocks.new()
	var memory := HllBossMemory.new()
	var generator := HllEnemyGenerator.create(
		HllBossNovelty.local(memory), HllBossUnlocks.with_source(memory, fake)
	)
	for seed_value in 60:
		assert_bool(_parts_of(generator.generate_minion(seed_value)).has("body_duck")).is_false()
	fake.open[&"room_bathroom"] = true
	var seen := false
	for seed_value in 200:
		seen = seen or _parts_of(generator.generate_minion(seed_value)).has("body_duck")
	assert_bool(seen).is_true()


class FakeUnlocks:
	extends RefCounted
	var open: Dictionary = {}

	func is_unlocked(id: StringName) -> bool:
		return open.has(id)

	func grant(id: StringName, _cause: StringName) -> void:
		open[id] = true


# --- boss variants ----------------------------------------------------------------


func test_a_variant_renames_reshapes_and_adds_a_move() -> void:
	var boss := HllBossFixture.shipped(&"vacuum_wraith")
	var variant := _generator().generate_variant(boss, 5)
	assert_object(variant).is_not_null()
	assert_str(variant.display_name).ends_with(boss.display_name)
	assert_str(variant.display_name).is_not_equal(boss.display_name)
	assert_float(variant.hp_mult).is_between(0.7, 1.5)
	assert_int(variant.part_ids.size()).is_equal(5)
	for move in boss.all_moves():
		assert_str(String(move.id)).is_not_equal(String(variant.extra_move.move.id))
	assert_bool(HllQuirks.EFFECTS.has(variant.quirk_effect)).is_true()


func test_a_variant_fights_with_its_new_name_hp_and_move() -> void:
	var boss := HllBossFixture.shipped(&"vacuum_wraith")
	var variant := _generator().generate_variant(boss, 5)
	var setup := HllBossSim.setup_for(1, boss, 2, HllBossMemory.new(), variant)
	var twisted := HllBossBattle.start(setup)
	assert_str(String(twisted.error)).is_empty()
	assert_str(twisted.enemy.display_name).is_equal(variant.display_name)
	assert_int(twisted.boss().max_hp).is_equal(
		HllBattleEngine.scaled_enemy_hp(
			roundi(boss.base_hp * variant.hp_mult * HllBossScaling.DUO_HP_SHARE), 2
		)
	)
	var used := false
	for seed_value in 12:
		var battle := HllBossBattle.start(
			HllBossSim.setup_for(seed_value, boss, 2, HllBossMemory.new(), variant)
		)
		for _i in 5:
			used = used or battle.plan.move_id == variant.extra_move.move.id
			if battle.is_finished():
				break
			HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_bool(used).is_true()


func test_a_variant_keeps_the_bosses_mechanic_and_weak_point() -> void:
	var boss := HllBossFixture.shipped(&"bathtime_kraken")
	var generator := _generator()
	for seed_value in 15:
		var variant := generator.generate_variant(boss, seed_value)
		var report := HllBossSim.run(seed_value, boss, 3, SMART, null, variant)
		assert_array(report.problems).is_empty()
		assert_str(String(report.outcome)).is_equal("won")
		assert_int(report.exposures).is_greater(0)


func test_a_variant_with_a_status_trait_brings_that_status_into_the_fight() -> void:
	var boss := HllBossFixture.shipped(&"dust_bunny_queen")
	var generator := _generator()
	var found := false
	for seed_value in 80:
		var variant := generator.generate_variant(boss, seed_value)
		if variant.extra_status == null:
			continue
		found = true
		assert_str(String(variant.extra_move.move.status_id)).is_equal(
			String(variant.extra_status.id)
		)
		var battle := HllBossBattle.start(
			HllBossSim.setup_for(seed_value, boss, 2, HllBossMemory.new(), variant)
		)
		assert_str(String(battle.error)).is_empty()
		break
	assert_bool(found).is_true()


func test_variants_do_not_repeat_over_many_requests() -> void:
	var boss := HllBossFixture.shipped(&"mirror_baby")
	var generator := _generator()
	var keys: Dictionary = {}
	for seed_value in 60:
		keys[generator.generate_variant(boss, seed_value).key] = true
	assert_int(keys.size()).is_equal(60)


# --- quirks -----------------------------------------------------------------------


func _quirk_fight(effect: StringName, strength: int, size: int = 2) -> HllBossBattle:
	var variant := HllBossVariant.new()
	variant.display_name = "Quirky Boss"
	variant.quirk_effect = effect
	variant.quirk_strength = strength
	variant.quirk_bark = "A quirk."
	var def := HllBossFixture.simple_def()
	return HllBossBattle.start(HllBossSim.setup_for(2, def, size, HllBossMemory.new(), variant))


func test_the_regen_quirk_heals_the_monster_each_round() -> void:
	var battle := _quirk_fight(HllQuirks.REGEN, 9)
	battle.boss().hp -= 60
	var before := battle.boss().hp
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_int(battle.boss().hp - before).is_equal(9)


func test_the_enrage_quirk_makes_a_hurt_monster_hyped_once() -> void:
	var battle := _quirk_fight(HllQuirks.ENRAGE, 0)
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_bool(battle.boss().statuses.has(&"hyped")).is_false()
	battle.boss().hp = int(battle.boss().max_hp * 0.3)
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_bool(battle.boss().statuses.has(&"hyped")).is_true()


func test_the_mess_quirk_makes_a_baby_sticky() -> void:
	var battle := _quirk_fight(HllQuirks.MESS, 1)
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	var sticky := 0
	for id in battle.engine.party_ids():
		sticky += 1 if battle.has_status(id, &"sticky") else 0
	assert_int(sticky).is_greater_equal(1)


func test_the_shield_quirk_lowers_the_monsters_guard_but_not_below_the_floor() -> void:
	var battle := _quirk_fight(HllQuirks.SHIELD_UP, 3)
	assert_float(battle.enemy.guard_mult).is_equal(1.0)
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_float(battle.enemy.guard_mult).is_equal_approx(0.7, 0.0001)
	var huge := _quirk_fight(HllQuirks.SHIELD_UP, 40)
	HllBossSim.step(huge, HllBossSim.Persona.SLEEPY)
	assert_float(huge.enemy.guard_mult).is_equal(HllQuirks.MIN_SHIELD)


func test_the_jitter_quirk_changes_what_the_monster_fears() -> void:
	var battle := _quirk_fight(HllQuirks.JITTER, 0)
	var fears: Dictionary = {}
	for _i in 10:
		HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
		fears[battle.boss().weakness] = true
		var move := battle.engine.move_data(battle.boss().weakness)
		assert_int(move.kind).is_equal(HllMove.Kind.ATTACK)
	assert_int(fears.size()).is_greater(1)


func test_the_bluster_quirk_brags_every_few_rounds() -> void:
	var battle := _quirk_fight(HllQuirks.BLUSTER, 2)
	for _i in 6:
		HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	var brags := 0
	for entry in battle.log:
		if entry["type"] == &"quirk" and entry["ref"] == HllQuirks.BLUSTER:
			brags += 1
			assert_str(String(entry["text"])).is_not_empty()
	assert_int(brags).is_greater_equal(2)


func test_a_quirk_the_game_does_not_know_does_nothing() -> void:
	var battle := _quirk_fight(&"explode", 5)
	HllBossSim.step(battle, HllBossSim.Persona.SLEEPY)
	assert_array(HllBossSim.check_boss(battle, 0)).is_empty()


# --- choosing the boss ------------------------------------------------------------


func test_the_boss_of_the_night_is_unlocked_and_rotates() -> void:
	var memory := HllBossMemory.new()
	var generator := _generator(memory)
	var picked: Array[StringName] = []
	for seed_value in 4:
		picked.append(generator.pick_boss(seed_value).id)
	assert_array(picked).contains([&"mismatched_sock_monster", &"dust_bunny_queen"])
	assert_array(picked).not_contains([&"vacuum_wraith"])
	assert_str(String(picked[0])).is_not_equal(String(picked[1]))
	assert_str(String(picked[2])).is_not_equal(String(picked[3]))


func test_a_new_discovery_brings_in_a_new_boss_first() -> void:
	var memory := HllBossMemory.new()
	var generator := _generator(memory)
	for seed_value in 4:
		generator.pick_boss(seed_value)
	HllBossUnlocks.local(memory).grant(&"room_closet", &"test")
	assert_str(String(generator.pick_boss(9).id)).is_equal("vacuum_wraith")


func test_with_no_boss_open_nothing_is_picked() -> void:
	var memory := HllBossMemory.new()
	var generator := HllEnemyGenerator.create(
		HllBossNovelty.local(memory), HllBossUnlocks.local(memory), HllContent.declare()
	)
	assert_object(generator.pick_boss(1)).is_null()
