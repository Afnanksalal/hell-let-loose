extends GdUnitTestSuite
## The pixel effect sheets (assets/fx/): fx.json validation, the shipped set, the game's
## effect references and stepped frame timing.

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


func test_the_middle_frame_of_every_effect_is_drawn() -> void:
	for fx_id: String in _ids():
		var sheet := HllFx.sheet(StringName(fx_id))
		var img := sheet.texture.get_image()
		var mid := img.get_region(Rect2i(sheet.region(floori(sheet.frames * 0.5))))
		assert_bool(mid.is_invisible()).override_failure_message(fx_id).is_false()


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
