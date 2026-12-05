# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The resource registry: stable ids, duplicates, dangling references, load order and
## localization keys.

const DIR := "user://test_registry"


func after_test() -> void:
	_clear(DIR)


static func _clear(dir: String) -> void:
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)


func _move(id: StringName, status: StringName = &"") -> HllMove:
	var move := HllMove.new()
	move.id = id
	move.display_name = String(id).capitalize()
	move.status_id = status
	return move


func _status(id: StringName) -> HllStatus:
	var status := HllStatus.new()
	status.id = id
	status.display_name = String(id).capitalize()
	return status


func _registry() -> HllRegistry:
	return HllContent.declare()


# --- lookup ------------------------------------------------------------------


func test_a_resource_is_found_by_kind_and_id() -> void:
	var registry := _registry()
	var move := _move(&"binky_blast")
	assert_str(registry.add(HllContent.KIND_MOVE, move)).is_empty()
	assert_bool(registry.has(HllContent.KIND_MOVE, &"binky_blast")).is_true()
	assert_object(registry.get_resource(HllContent.KIND_MOVE, &"binky_blast")).is_same(move)
	assert_object(registry.get_entry(HllContent.KIND_MOVE, &"binky_blast").resource).is_same(move)
	assert_array(registry.validate()).is_empty()


func test_the_same_id_in_two_kinds_is_not_a_clash() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"cozy"))
	registry.add(HllContent.KIND_STATUS, _status(&"cozy"))
	assert_bool(registry.has(HllContent.KIND_MOVE, &"cozy")).is_true()
	assert_bool(registry.has(HllContent.KIND_STATUS, &"cozy")).is_true()
	assert_array(registry.validate()).is_empty()


func test_unknown_ids_and_kinds_return_nothing() -> void:
	var registry := _registry()
	assert_object(registry.get_resource(HllContent.KIND_MOVE, &"nope")).is_null()
	assert_object(registry.get_entry(&"nokind", &"x")).is_null()
	assert_bool(registry.has(&"nokind", &"x")).is_false()
	assert_array(registry.ids(&"nokind")).is_empty()
	assert_int(registry.count(&"nokind")).is_equal(0)


func test_ids_are_sorted_whatever_the_insert_order() -> void:
	var registry := _registry()
	for id: StringName in [&"zeta", &"alpha", &"mid"]:
		registry.add(HllContent.KIND_MOVE, _move(id))
	assert_array(registry.ids(HllContent.KIND_MOVE)).is_equal([&"alpha", &"mid", &"zeta"])
	assert_int(registry.count(HllContent.KIND_MOVE)).is_equal(3)


# --- order independence ------------------------------------------------------


func _fill(order: Array) -> HllRegistry:
	var registry := _registry()
	var items: Array[Array] = [
		[HllContent.KIND_MOVE, _move(&"a_move", &"ghost_status"), "res://m/a_move.tres"],
		[HllContent.KIND_MOVE, _move(&"dup"), "res://m/dup.tres"],
		[HllContent.KIND_MOVE, _move(&"dup"), "res://other/dup.tres"],
		[HllContent.KIND_MOVE, _move(&"wrong"), "res://m/mismatch.tres"],
		[HllContent.KIND_STATUS, _status(&"sticky"), "res://s/sticky.tres"],
		[HllContent.KIND_STATUS, _status(&"Bad Id"), "res://s/bad.tres"],
	]
	for i: int in order:
		var item: Array = items[i]
		registry.add(item[0], item[1], item[2])
	return registry


func test_the_registry_does_not_depend_on_the_order_of_loading() -> void:
	var orders: Array[Array] = [
		[0, 1, 2, 3, 4, 5], [5, 4, 3, 2, 1, 0], [2, 0, 5, 1, 4, 3], [1, 2, 3, 0, 5, 4]
	]
	var baseline := _fill(orders[0])
	for order in orders:
		var other := _fill(order)
		for kind in [HllContent.KIND_MOVE, HllContent.KIND_STATUS]:
			assert_array(other.ids(kind)).is_equal(baseline.ids(kind))
		assert_array(other.validate()).is_equal(baseline.validate())
		assert_array(other.source_texts().keys()).contains_exactly_in_any_order(
			baseline.source_texts().keys()
		)


# --- invalid content ---------------------------------------------------------


func test_a_duplicate_id_drops_every_claimant_and_names_the_files() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"dup"), "res://b/dup.tres")
	var again := registry.add(HllContent.KIND_MOVE, _move(&"dup"), "res://a/dup.tres")
	assert_str(again).is_equal("duplicate id")
	assert_bool(registry.has(HllContent.KIND_MOVE, &"dup")).is_false()
	var problems := registry.validate()
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("res://a/dup.tres, res://b/dup.tres")


func test_a_third_claimant_stays_out_too() -> void:
	var registry := _registry()
	for i in 3:
		registry.add(HllContent.KIND_MOVE, _move(&"dup"), "res://p%d/dup.tres" % i)
	assert_bool(registry.has(HllContent.KIND_MOVE, &"dup")).is_false()
	assert_str(registry.validate()[0]).contains("p2")


func test_ids_must_be_lower_snake_case() -> void:
	var registry := _registry()
	for bad: String in [
		"", "Upper", "has space", "1leading", "dash-ed", "x".repeat(65), "caf\u00e9"
	]:
		assert_str(registry.add(HllContent.KIND_MOVE, _move(StringName(bad)))).is_not_empty()
	assert_int(registry.count(HllContent.KIND_MOVE)).is_equal(0)
	assert_str(registry.add(HllContent.KIND_MOVE, _move(StringName("x".repeat(64))))).is_empty()


func test_the_id_must_match_the_file_name() -> void:
	var registry := _registry()
	var problem := registry.add(HllContent.KIND_MOVE, _move(&"one"), "res://m/two.tres")
	assert_str(problem).contains("does not match the file name")
	assert_bool(registry.has(HllContent.KIND_MOVE, &"one")).is_false()


func test_a_resource_of_the_wrong_class_is_refused() -> void:
	var registry := _registry()
	var problem := registry.add(HllContent.KIND_MOVE, _status(&"cozy"))
	assert_str(problem).contains("expected a HllMove")
	assert_str(registry.add(HllContent.KIND_MOVE, Resource.new())).contains("expected a HllMove")


func test_null_resources_and_undeclared_kinds_are_refused() -> void:
	var registry := _registry()
	assert_str(registry.add(HllContent.KIND_MOVE, null)).contains("missing")
	assert_str(registry.add(&"nokind", _move(&"x"))).contains("not declared")
	assert_int(registry.validate().size()).is_equal(2)


func test_a_reference_to_an_unknown_id_is_reported_and_fixed_by_adding_it() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"zap", &"zapped"))
	var problems := registry.validate()
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("status_id refers to unknown status 'zapped'")
	registry.add(HllContent.KIND_STATUS, _status(&"zapped"))
	assert_array(registry.validate()).is_empty()


func test_an_enemy_must_point_at_known_moves() -> void:
	var registry := _registry()
	var enemy := HllEnemy.new()
	enemy.id = &"boo"
	enemy.moves = [_move(&"boo_hit")]
	enemy.weakness = &"missing_weakness"
	registry.add(HllContent.KIND_ENEMY, enemy)
	var text := "\n".join(registry.validate())
	assert_str(text).contains("unknown move 'boo_hit'")
	assert_str(text).contains("unknown move 'missing_weakness'")


func test_a_follow_up_must_name_a_storylet() -> void:
	var registry := _registry()
	var story := HllStorylet.new()
	story.id = &"first"
	story.choices = [{"label": "Go", "follow_up": &"second"}, {"label": "Stay"}]
	registry.add(HllContent.KIND_STORYLET, story)
	assert_str(registry.validate()[0]).contains("unknown storylet 'second'")
	var second := HllStorylet.new()
	second.id = &"second"
	registry.add(HllContent.KIND_STORYLET, second)
	assert_array(registry.validate()).is_empty()


# --- files -------------------------------------------------------------------


func test_scan_dir_reads_tres_files_and_ignores_the_rest() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	assert_int(ResourceSaver.save(_move(&"file_move"), DIR + "/file_move.tres")).is_equal(OK)
	assert_int(ResourceSaver.save(_move(&"other_move"), DIR + "/other_move.tres")).is_equal(OK)
	var note := FileAccess.open(DIR + "/notes.txt", FileAccess.WRITE)
	note.store_string("not a resource")
	note.close()
	var registry := _registry()
	registry.scan_dir(HllContent.KIND_MOVE, DIR)
	assert_array(registry.ids(HllContent.KIND_MOVE)).is_equal([&"file_move", &"other_move"])
	assert_array(registry.validate()).is_empty()
	assert_str(registry.get_entry(HllContent.KIND_MOVE, &"file_move").path).is_equal(
		DIR + "/file_move.tres"
	)


func test_scan_dir_reports_a_file_of_the_wrong_kind() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	ResourceSaver.save(_status(&"cozy"), DIR + "/cozy.tres")
	var registry := _registry()
	registry.scan_dir(HllContent.KIND_MOVE, DIR)
	assert_int(registry.count(HllContent.KIND_MOVE)).is_equal(0)
	assert_str(registry.validate()[0]).contains("expected a HllMove")


func test_scan_dir_of_a_missing_folder_adds_nothing() -> void:
	var registry := _registry()
	registry.scan_dir(HllContent.KIND_MOVE, "user://does_not_exist")
	assert_int(registry.count(HllContent.KIND_MOVE)).is_equal(0)


# --- localization ------------------------------------------------------------


func test_localization_keys_are_kind_id_field() -> void:
	assert_str(HllRegistry.loc_key(&"move", &"binky_blast", "name")).is_equal(
		"move.binky_blast.name"
	)


func test_source_texts_cover_names_and_story_lines() -> void:
	var registry := _registry()
	var move := _move(&"zap")
	move.flavor = "Bzzt."
	registry.add(HllContent.KIND_MOVE, move)
	var story := HllStorylet.new()
	story.id = &"tale"
	story.text = "Once."
	story.choices = [{"label": "Yes"}, {"label": ""}]
	registry.add(HllContent.KIND_STORYLET, story)
	var texts := registry.source_texts()
	assert_str(texts["move.zap.name"]).is_equal("Zap")
	assert_str(texts["move.zap.flavor"]).is_equal("Bzzt.")
	assert_str(texts["storylet.tale.text"]).is_equal("Once.")
	assert_str(texts["storylet.tale.choice_0_label"]).is_equal("Yes")
	assert_bool(texts.has("storylet.tale.choice_1_label")).is_false()


func _locale_for(registry: HllRegistry) -> HllLocale:
	var locale := HllLocale.new()
	assert_str(locale.set_strings(&"en", registry.source_texts())).is_empty()
	return locale


func test_a_matching_catalogue_has_no_problems() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"zap"))
	assert_array(registry.check_locale(_locale_for(registry))).is_empty()


func test_check_locale_reports_missing_stale_and_changed_texts() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"zap"))
	var locale := HllLocale.new()
	locale.set_strings(&"en", {"move.old.name": "Gone", "move.zap.name": "Different"})
	var text := "\n".join(registry.check_locale(locale))
	assert_str(text).contains("move.old.name: no resource uses this key")
	assert_str(text).contains("move.zap.name: text differs from the resource")
	var empty := HllLocale.new()
	assert_str("\n".join(registry.check_locale(empty))).contains("move.zap.name: missing from en")


func test_lookup_falls_back_to_the_authored_text_without_failing() -> void:
	var locale := HllLocale.new()
	locale.set_strings(&"fr", {"move.zap.name": "Zappe"})
	assert_str(locale.text("move.zap.name", "Zap")).is_equal("Zappe")
	assert_str(locale.text("move.other.name", "Other")).is_equal("Other")
	assert_str(locale.text("move.other.name")).is_empty()


# --- the shipped content -----------------------------------------------------


func test_the_shipped_content_is_consistent_and_localized() -> void:
	assert_array(HllContent.check()).is_empty()


func test_the_content_registry_finds_everything_the_battle_code_names() -> void:
	var registry := HllContent.load_all()
	for member: Dictionary in HllBattle.DEMO_PARTY:
		for id: StringName in member["moves"]:
			assert_bool(registry.has(HllContent.KIND_MOVE, id)).is_true()
	for id: StringName in HllBattleStage.STATUS_COLORS:
		assert_bool(registry.has(HllContent.KIND_STATUS, id)).is_true()
	assert_bool(registry.has(HllContent.KIND_ENEMY, HllGame.DEFAULT_ENEMY)).is_true()
	for id in HllLoopRules.MOVE_SETS.reduce(
		func(all: Array, moves: Array) -> Array: return all + moves, []
	):
		assert_bool(registry.has(HllContent.KIND_MOVE, id)).is_true()


func test_the_registry_holds_every_storylet_the_selector_loads() -> void:
	var registry := HllContent.load_all()
	var selector := HllStorySelector.load_dir(HllContent.STORY_DIR)
	assert_int(registry.count(HllContent.KIND_STORYLET)).is_equal(selector.storylets.size())
	for storylet in selector.storylets:
		assert_object(registry.get_resource(HllContent.KIND_STORYLET, storylet.id)).is_same(
			storylet
		)


func test_extra_texts_are_checked_with_the_catalogue() -> void:
	var registry := _registry()
	registry.add(HllContent.KIND_MOVE, _move(&"zap"))
	var locale := _locale_for(registry)
	var extra := {"battle.test.line": "Hello"}
	assert_str("\n".join(registry.check_locale(locale, extra))).contains(
		"battle.test.line: missing from en"
	)
	var strings := registry.source_texts()
	strings.merge(extra)
	var full := HllLocale.new()
	assert_str(full.set_strings(&"en", strings)).is_empty()
	assert_array(registry.check_locale(full, extra)).is_empty()
	assert_str("\n".join(registry.check_locale(full))).contains(
		"battle.test.line: no resource uses this key"
	)


func test_the_shipped_catalogue_covers_the_ui_texts_and_combos() -> void:
	var registry := HllContent.load_all()
	assert_int(registry.count(HllContent.KIND_COMBO)).is_equal(3)
	var strings := registry.source_texts()
	assert_bool(strings.has("combo.wail_and_bomb.name")).is_true()
	assert_bool(strings.has("enemy.sock_monster.surge_name")).is_true()
	for key: String in HllContent.UI_TEXTS:
		assert_bool(HllContent.locale().has(key)).is_true()
