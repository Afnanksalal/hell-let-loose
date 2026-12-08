extends GdUnitTestSuite
## Battle content comes from the registry: stable ids, any order, checked.


func _shipped_copy(order_reversed: bool) -> HllRegistry:
	var source := HllContent.shared()
	var out := HllContent.declare()
	var kinds := source.kinds()
	if order_reversed:
		kinds.reverse()
	for kind in kinds:
		var ids := source.ids(kind)
		if order_reversed:
			ids.reverse()
		for id in ids:
			out.add(kind, source.get_resource(kind, id), source.get_entry(kind, id).path)
	return out


func test_the_shipped_battle_content_has_no_problems() -> void:
	assert_array(HllBattleData.check()).is_empty()


func test_ids_come_from_the_registry_and_are_sorted() -> void:
	assert_array(HllBattleData.enemy_ids()).is_equal([&"haunted_mobile", &"sock_monster"])
	var babies := HllBattleData.baby_move_ids()
	assert_int(babies.size()).is_equal(8)
	assert_array(babies).contains([&"binky_blast", &"cuddle_heal", &"tantrum_wail"])
	assert_array(babies).not_contains([&"sock_slam"])
	assert_int(HllBattleData.combos().size()).is_equal(3)
	assert_str(String(HllBattleData.combos()[0].id)).is_equal("snuggle_pile")
	assert_int(HllBattleData.statuses().size()).is_equal(5)


func test_lookup_by_id_and_unknown_ids() -> void:
	assert_str(String(HllBattleData.move(&"binky_blast").id)).is_equal("binky_blast")
	assert_str(String(HllBattleData.enemy(&"sock_monster").id)).is_equal("sock_monster")
	assert_object(HllBattleData.move(&"nope")).is_null()
	assert_object(HllBattleData.enemy(&"nope")).is_null()


func test_loading_does_not_depend_on_the_order_content_arrives_in() -> void:
	var forward := _shipped_copy(false)
	var backward := _shipped_copy(true)
	for kind in forward.kinds():
		assert_array(backward.ids(kind)).is_equal(forward.ids(kind))
	assert_array(HllBattleData.baby_move_ids(backward)).is_equal(
		HllBattleData.baby_move_ids(forward)
	)
	assert_array(HllBattleData.trial_battles(backward)).is_equal(
		HllBattleData.trial_battles(forward)
	)


func test_a_trial_battle_runs_for_every_enemy() -> void:
	assert_array(HllBattleData.trial_battles(HllContent.shared())).is_empty()


func test_a_missing_reference_fails_the_check() -> void:
	var registry := _shipped_copy(false)
	var bad := HllCombo.new()
	bad.id = &"ghost_combo"
	bad.move_a = &"binky_blast"
	bad.move_b = &"no_such_move"
	registry.add(HllContent.KIND_COMBO, bad)
	var text := "\n".join(HllBattleData.check(registry))
	assert_str(text).contains("combo 'ghost_combo': move_b refers to unknown move 'no_such_move'")


func test_two_enemies_with_one_id_are_both_dropped_and_reported() -> void:
	var registry := _shipped_copy(false)
	var twin := HllBattleData.enemy(&"sock_monster").duplicate() as HllEnemy
	registry.add(HllContent.KIND_ENEMY, twin)
	assert_bool(registry.has(HllContent.KIND_ENEMY, &"sock_monster")).is_false()
	var text := "\n".join(HllBattleData.check(registry))
	assert_str(text).contains("enemy 'sock_monster': id is claimed by")


func test_an_enemy_the_engine_refuses_fails_the_check() -> void:
	var registry := _shipped_copy(false)
	var broken := HllEnemy.new()
	broken.id = &"broken_foe"
	broken.hp = 50
	broken.moves = [HllBattleData.move(&"sock_slam")]
	broken.guard_mult = 0.0
	registry.add(HllContent.KIND_ENEMY, broken)
	var text := "\n".join(HllBattleData.check(registry))
	assert_str(text).contains("enemy 'broken_foe' cannot start a battle (bad_enemy)")


func test_a_registry_without_enemies_or_baby_moves_fails() -> void:
	var empty := HllContent.declare()
	var text := "\n".join(HllBattleData.trial_battles(empty))
	assert_str(text).contains("there are no enemies")
	assert_str(text).contains("there are no baby moves")


func test_a_status_a_move_needs_but_the_content_lacks_fails() -> void:
	var registry := HllContent.declare()
	var ids: Array[StringName] = [&"tantrum_wail"]
	for id in ids:
		registry.add(HllContent.KIND_MOVE, HllBattleData.move(id))
	var foe := HllBattleData.enemy(&"sock_monster")
	registry.add(HllContent.KIND_ENEMY, foe)
	for enemy_move in foe.moves:
		registry.add(HllContent.KIND_MOVE, enemy_move)
	var text := "\n".join(HllBattleData.trial_battles(registry))
	assert_str(text).contains("unknown_status")


func test_the_story_selector_reads_the_registry_in_id_order() -> void:
	var selector := HllStorySelector.from_registry(HllContent.shared())
	var ids: Array[String] = []
	for storylet in selector.storylets:
		ids.append(String(storylet.id))
	var sorted := ids.duplicate()
	sorted.sort()
	assert_array(ids).is_equal(sorted)
	assert_int(selector.storylets.size()).is_equal(
		HllContent.shared().count(HllContent.KIND_STORYLET)
	)
	var backward := HllStorySelector.from_registry(_shipped_copy(true))
	assert_int(backward.storylets.size()).is_equal(selector.storylets.size())
	for i in selector.storylets.size():
		assert_str(String(backward.storylets[i].id)).is_equal(String(selector.storylets[i].id))


func test_a_storylet_folder_with_a_bad_file_is_reported_by_the_check() -> void:
	var registry := HllContent.declare()
	registry.scan_dir(HllContent.KIND_STORYLET, "res://game/data/moves")
	assert_bool(registry.validate().is_empty()).is_false()
	assert_int(HllStorySelector.load_dir("res://game/data/moves").storylets.size()).is_equal(0)
