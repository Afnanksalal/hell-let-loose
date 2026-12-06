# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The battle tables with the effects skills added (D138): shipped content is untouched, the
## engine accepts the merged tables, and a plain table simply drops what it does not know.

const F = preload("res://tests/effects/effects_fixture.gd")
const ANA: StringName = EffectsFixture.ANA


func _seat(moves: Array[StringName]) -> HllBattleParticipant:
	return HllBattleParticipant.make(ANA, "Baby", 60, moves)


func test_the_merged_tables_hold_the_shipped_content_and_the_effects_content() -> void:
	var tables := HllEffectsBattle.shared()
	var shipped := HllBattleData.all_moves()
	for id: StringName in shipped:
		assert_bool(tables.moves().has(id)).is_true()
	for id: StringName in HllBattleData.statuses():
		assert_bool(tables.statuses().has(id)).is_true()
	assert_int(tables.moves().size()).is_equal(
		shipped.size() + HllContent.shared().count(HllEffectsContent.KIND_MOVE)
	)
	assert_int(tables.statuses().size()).is_equal(
		HllBattleData.statuses().size() + HllContent.shared().count(HllEffectsContent.KIND_STATUS)
	)


func test_a_copy_of_the_tables_cannot_change_them() -> void:
	var tables := HllEffectsBattle.shared()
	var before := tables.moves().size()
	var copy := tables.moves()
	copy.erase(&"diaper_barrage")
	assert_int(tables.moves().size()).is_equal(before)
	tables.combos().clear()
	assert_int(tables.combos().size()).is_greater(3)


func test_the_engine_accepts_the_merged_tables_for_every_enemy() -> void:
	for enemy_id in HllBattleData.enemy_ids():
		var engine := HllEffectsBattle.shared().create_engine(
			1, [_seat([&"diaper_barrage", &"binky_blast"])] as Array[HllBattleParticipant], enemy_id
		)
		assert_object(engine).override_failure_message(String(enemy_id)).is_not_null()
		assert_array(engine.check_invariants()).is_empty()


func test_the_plain_tables_do_not_know_an_effects_skill() -> void:
	var seat := _seat([&"diaper_barrage"])
	var engine := HllBattleEngine.create_default(
		1, [seat] as Array[HllBattleParticipant], &"sock_monster"
	)
	assert_object(engine).is_null()


func test_a_bad_party_or_enemy_gives_no_engine() -> void:
	var tables := HllEffectsBattle.shared()
	(
		assert_object(tables.create_engine(1, [] as Array[HllBattleParticipant], &"sock_monster"))
		. is_null()
	)
	(
		assert_object(
			tables.create_engine(
				1, [_seat([&"binky_blast"])] as Array[HllBattleParticipant], &"no_enemy"
			)
		)
		. is_null()
	)
	(
		assert_object(
			tables.create_engine(
				1, [_seat([&"not_a_move"])] as Array[HllBattleParticipant], &"sock_monster"
			)
		)
		. is_null()
	)


func test_the_plain_tables_drop_the_skills_the_household_would_lend() -> void:
	var effects := EffectsFixture.shipped([ANA])
	var held: HllEffectsData.Held = effects.data.actors[ANA]
	var entry := HllEffectsData.Entry.new()
	entry.id = &"gassy"
	entry.level = 1
	entry.nights = 1
	held.order.append(&"gassy")
	held.entries[&"gassy"] = entry
	var bonus := HllPowerBook.Bonus.new()
	effects.apply_battle(ANA, bonus)
	var base := _seat([&"binky_blast"])
	assert_array(HllPowerBook.apply_to(base, bonus, HllBattleData.all_moves()).move_ids).is_equal(
		[&"binky_blast"]
	)
	(
		assert_array(HllPowerBook.apply_to(base, bonus, HllEffectsBattle.shared().moves()).move_ids)
		. is_equal([&"binky_blast", &"fart_jetpack"])
	)


func test_tables_built_from_another_registry_follow_that_registry() -> void:
	var registry := HllContent.load_all()
	var tables := HllEffectsBattle.from_registry(registry)
	assert_int(tables.moves().size()).is_equal(HllEffectsBattle.shared().moves().size())
	var empty := HllEffectsBattle.from_registry(HllContent.declare())
	assert_int(empty.moves().size()).is_equal(0)
	assert_array(empty.combos()).is_empty()


func test_the_combos_are_listed_shipped_first_then_effects() -> void:
	var tables := HllEffectsBattle.shared()
	var shipped := HllBattleData.combos()
	for i in shipped.size():
		assert_str(String(tables.combos()[i].id)).is_equal(String(shipped[i].id))
	var ids: Array[String] = []
	for combo in tables.combos().slice(shipped.size()):
		ids.append(String(combo.id))
	var sorted := ids.duplicate()
	sorted.sort()
	assert_array(ids).is_equal(sorted)
