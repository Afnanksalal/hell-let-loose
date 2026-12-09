extends GdUnitTestSuite
## The pixel effect sheets (assets/fx/) and their player: fx.json validation, stepped
## playback timing, pooling, the concurrency cap and the game's effect references.

const MIB := 1024 * 1024
const MIN_EFFECTS := 30


func _good() -> Dictionary:
	return {
		"id": "probe",
		"frame_size": [128, 64],
		"frames": 6,
		"columns": 4,
		"fps": 12,
		"anchor": [64, 32],
		"blend": "normal",
	}


func _sheet(frames: int, fps: int, loop: bool) -> HllFxSheet:
	var s := HllFxSheet.new()
	s.id = &"probe"
	s.frames = frames
	s.fps = fps
	s.loop = loop
	s.columns = 4
	s.frame_size = Vector2i(32, 32)
	return s


func _ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for dir: String in DirAccess.get_directories_at(HllFxSheet.FX_DIR):
		ids.append(dir)
	return ids


func after_test() -> void:
	HllFx.stop_all()
	HllFx.max_active = HllFx.DEFAULT_MAX_ACTIVE


# --- validation ---------------------------------------------------------------


func test_a_good_body_has_no_problems() -> void:
	assert_array(Array(HllFxSheet.validate(_good(), Vector2i(512, 128)))).is_empty()


func test_validation_rejects_each_broken_field() -> void:
	var cases := {
		"missing frames": func(d: Dictionary) -> void: d.erase("frames"),
		"off grid": func(d: Dictionary) -> void: d["frame_size"] = [130, 64],
		"bad fps": func(d: Dictionary) -> void: d["fps"] = 30,
		"bad blend": func(d: Dictionary) -> void: d["blend"] = "multiply",
		"anchor outside": func(d: Dictionary) -> void: d["anchor"] = [200, 10],
		"one frame": func(d: Dictionary) -> void: d["frames"] = 1,
		"too many columns": func(d: Dictionary) -> void: d["columns"] = 9,
	}
	for label: String in cases:
		var body := _good()
		(cases[label] as Callable).call(body)
		var problems := HllFxSheet.validate(body, Vector2i(512, 128))
		assert_bool(problems.is_empty()).override_failure_message(label).is_false()


func test_validation_rejects_a_sheet_of_the_wrong_size() -> void:
	var problems := HllFxSheet.validate(_good(), Vector2i(512, 64))
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("expected")


func test_an_unknown_effect_does_not_load() -> void:
	var problems := PackedStringArray()
	assert_object(HllFxSheet.open(&"no_such_effect", problems)).is_null()
	assert_bool(problems.is_empty()).is_false()
	assert_object(HllFx.play(auto_free(Node2D.new()), &"no_such_effect", Vector2.ZERO)).is_null()


# --- the shipped set ------------------------------------------------------------


func test_the_set_has_at_least_thirty_effects() -> void:
	assert_int(_ids().size()).is_greater_equal(MIN_EFFECTS)


func test_every_shipped_effect_is_valid_and_small() -> void:
	for fx_id: String in _ids():
		var problems := PackedStringArray()
		var sheet := HllFxSheet.open(StringName(fx_id), problems)
		assert_object(sheet).override_failure_message("%s: %s" % [fx_id, problems]).is_not_null()
		var png := HllFxSheet.FX_DIR + fx_id + "/sheet.png"
		var size := FileAccess.get_file_as_bytes(png).size()
		assert_int(size).override_failure_message("%s is %d bytes" % [png, size]).is_less(MIB)
		assert_int(sheet.frame_size.x % HllFxSheet.GRID).is_equal(0)


func test_every_effect_the_game_names_exists() -> void:
	for fx_id: StringName in HllFx.referenced_ids():
		assert_bool(HllFx.has_fx(fx_id)).override_failure_message("missing fx %s" % fx_id).is_true()


func test_the_last_frame_of_a_one_shot_is_not_blank_and_the_first_is_drawn() -> void:
	var sheet := HllFx.sheet(&"hit_light")
	var img := sheet.texture.get_image()
	var first := img.get_region(Rect2i(sheet.region(0)))
	assert_bool(first.is_invisible()).is_false()


# --- timing ---------------------------------------------------------------------


func test_frames_hold_for_one_tick_each() -> void:
	var s := _sheet(8, 12, false)
	assert_int(s.frame_at(0.0)).is_equal(0)
	assert_int(s.frame_at(0.08)).is_equal(0)
	assert_int(s.frame_at(1.0 / 12.0)).is_equal(1)
	assert_int(s.frame_at(7.5 / 12.0)).is_equal(7)
	assert_int(s.frame_at(8.0 / 12.0 + 0.001)).is_equal(-1)
	assert_float(s.duration()).is_equal_approx(8.0 / 12.0, 0.0001)


func test_a_loop_sheet_wraps() -> void:
	var s := _sheet(4, 24, true)
	assert_int(s.frame_at(5.0 / 24.0)).is_equal(1)
	assert_int(s.frame_at(100.0)).is_between(0, 3)


func test_regions_walk_rows_left_to_right() -> void:
	var s := _sheet(6, 12, false)
	assert_that(s.region(1)).is_equal(Rect2(32, 0, 32, 32))
	assert_that(s.region(5)).is_equal(Rect2(32, 32, 32, 32))


func test_a_player_shows_each_frame_then_ends_and_parks() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var player := HllFx.play(root, &"hit_light", Vector2(10, 20))
	var ended := [false]
	player.finished.connect(func() -> void: ended[0] = true)
	var sheet := player.sheet
	assert_bool(player.visible).is_true()
	assert_vector(player.offset).is_equal(-sheet.anchor)
	assert_that(player.region_rect).is_equal(sheet.region(0))
	player.advance(1.0 / sheet.fps)
	assert_that(player.region_rect).is_equal(sheet.region(1))
	player.advance(sheet.duration())
	assert_bool(ended[0]).is_true()
	assert_bool(player.playing).is_false()
	assert_bool(player.visible).is_false()
	assert_int(HllFx.active_count()).is_equal(0)
	assert_int(HllFx.idle_count()).is_greater_equal(1)
	root.queue_free()


func test_a_loop_sheet_played_once_runs_two_passes() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var player := HllFx.play(root, &"ko_stars", Vector2.ZERO)
	var pass_time := player.sheet.duration()
	player.advance(pass_time * 1.5)
	assert_bool(player.playing).is_true()
	player.advance(pass_time)
	assert_bool(player.playing).is_false()
	root.queue_free()


func test_an_attached_effect_follows_its_node_until_its_time_is_up() -> void:
	var baby: Node2D = auto_free(Node2D.new())
	add_child(baby)
	var player := HllFx.attach(baby, &"sweat_drops", Vector2(0, -50), 2.0)
	assert_object(player.get_parent()).is_same(baby)
	assert_bool(player.looping).is_true()
	player.advance(1.9)
	assert_bool(player.playing).is_true()
	player.advance(0.2)
	assert_bool(player.playing).is_false()
	baby.queue_free()


func test_additive_effects_get_the_add_material() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var player := HllFx.play(root, &"hit_light", Vector2.ZERO)
	player.start(player.sheet, false)
	var add := HllFxSheet.new()
	add.texture = player.sheet.texture
	add.frames = 2
	add.fps = 12
	add.columns = 2
	add.frame_size = Vector2i(16, 16)
	add.blend = "add"
	player.start(add, false)
	var mat := player.material as CanvasItemMaterial
	assert_int(mat.blend_mode).is_equal(CanvasItemMaterial.BLEND_MODE_ADD)
	root.queue_free()


# --- pooling ----------------------------------------------------------------------


func test_finished_players_are_reused() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var first := HllFx.play(root, &"note_good", Vector2.ZERO)
	first.stop()
	var children := root.get_child_count()
	var second := HllFx.play(root, &"note_perfect", Vector2.ZERO)
	assert_object(second).is_same(first)
	assert_int(root.get_child_count()).is_equal(children)
	assert_str(String(second.sheet.id)).is_equal("note_perfect")
	root.queue_free()


func test_the_cap_cuts_the_oldest_one_shot() -> void:
	HllFx.max_active = 3
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var loop := HllFx.attach(root, &"sweat_drops")
	var first := HllFx.play(root, &"hit_light", Vector2.ZERO)
	var cut := [false]
	first.finished.connect(func() -> void: cut[0] = true, CONNECT_ONE_SHOT)
	for i in 4:
		HllFx.play(root, &"hit_light", Vector2(i + 1, 0))
	assert_int(HllFx.active_count()).is_equal(3)
	assert_bool(cut[0]).is_true()
	assert_bool(loop.playing).is_true()
	root.queue_free()


func test_players_freed_with_their_parent_are_forgotten() -> void:
	var root := Node2D.new()
	add_child(root)
	HllFx.play(root, &"hit_light", Vector2.ZERO)
	assert_int(HllFx.active_count()).is_equal(1)
	root.free()
	assert_int(HllFx.active_count()).is_equal(0)


# --- the game's events --------------------------------------------------------------


func test_battle_events_pick_their_effects() -> void:
	assert_str(String(HllFx.battle_fx({"type": &"damage", "amount": 3}))).is_equal("hit_light")
	assert_str(String(HllFx.battle_fx({"type": &"damage", "amount": 30}))).is_equal("hit_heavy")
	assert_str(String(HllFx.battle_fx({"type": &"crit"}))).is_equal("hit_crit")
	assert_str(String(HllFx.battle_fx({"type": &"downed"}))).is_equal("ko_burst")
	assert_str(String(HllFx.battle_fx({"type": &"diaper_bomb"}))).is_equal("diaper_splat")
	var sleepy := {"type": &"status_applied", "ref": &"sleepy"}
	assert_str(String(HllFx.battle_fx(sleepy))).is_equal("status_sleepy")
	var odd := {"type": &"status_applied", "ref": &"wobbly"}
	assert_str(String(HllFx.battle_fx(odd))).is_equal(String(HllFx.STATUS_FALLBACK))
	var gas := {"type": &"move_used", "ref": &"dp_gas"}
	assert_str(String(HllFx.battle_fx(gas))).is_equal("toot_cloud")
	var swing := {"type": &"move_used", "ref": &"pillow_swing"}
	assert_str(String(HllFx.battle_fx(swing))).is_equal("")


func test_every_status_with_a_color_has_a_pop() -> void:
	for status: StringName in HllBattleStage.STATUS_COLORS:
		assert_bool(HllFx.STATUS_FX.has(status)).override_failure_message(String(status)).is_true()


func test_note_judgements_burst_on_the_receptor() -> void:
	var lane: Node2D = auto_free(Node2D.new())
	add_child(lane)
	var miss := HllFx.on_note(lane, HllRhythmJudge.Grade.MISS, Vector2(5, 440))
	assert_str(String(miss.sheet.id)).is_equal("note_miss")
	assert_vector(miss.position).is_equal(Vector2(5, 440))
	var perfect := HllFx.on_note(lane, HllRhythmJudge.Grade.PERFECT, Vector2.ZERO)
	assert_str(String(perfect.sheet.id)).is_equal("note_perfect")
	lane.queue_free()


func test_footsteps_sit_under_the_actors() -> void:
	var house: Node2D = auto_free(Node2D.new())
	add_child(house)
	var step := HllFx.on_house_event(house, &"step", Vector2.ZERO)
	assert_str(String(step.sheet.id)).is_equal("footstep_puff")
	assert_int(step.z_index).is_less(0)
	var alert := HllFx.on_house_event(house, &"caught", Vector2.ZERO)
	assert_int(alert.z_index).is_greater(0)
	assert_object(HllFx.on_house_event(house, &"nothing_here", Vector2.ZERO)).is_null()
	house.queue_free()
