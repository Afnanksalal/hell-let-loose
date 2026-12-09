extends GdUnitTestSuite
## HllRigData: the shipped fixture passes, and each class of bad rig.json is refused
## with a sentence that names what is wrong.

const BIG_DIR: String = "user://rig_validator_big"


func _expect_problem(changed: Dictionary, words: String) -> void:
	var rig := HllRigFixture.parse(changed)
	(
		assert_bool(rig.ok())
		. override_failure_message("expected a problem with '%s'" % words)
		. is_false()
	)
	assert_str(HllRigFixture.joined(rig)).contains(words)


func test_the_fixture_rig_is_valid_and_complete() -> void:
	var rig := HllRigFixture.data()
	assert_array(rig.problems).is_empty()
	assert_array(rig.gaps).is_empty()
	assert_str(String(rig.id)).is_equal("base_baby")
	assert_int(rig.bones.size()).is_equal(16)
	assert_int(rig.draw_order.size()).is_equal(rig.parts.size() + rig.slots.size())


func test_draw_order_is_z_then_declaration() -> void:
	var rig := HllRigFixture.data()
	for i in range(1, rig.draw_order.size()):
		var a := rig.draw_order[i - 1]
		var b := rig.draw_order[i]
		assert_bool(a.z <= b.z).is_true()
	# leg_l and leg_r share z 0: file order holds.
	assert_str(String(rig.draw_order[0].id)).is_equal("leg_l")
	assert_str(String(rig.draw_order[1].id)).is_equal("leg_r")


func test_identity_swap_sets_join_the_matching_slots() -> void:
	var rig := HllRigFixture.data()
	var outfit: HllRigData.Piece = rig.slots[&"outfit_torso"]
	assert_bool(outfit.frames.has(&"outfit_onesie")).is_true()
	assert_bool(outfit.frames.has(&"outfit_pajamas")).is_true()
	assert_bool((rig.slots[&"headwear"] as HllRigData.Piece).frames.has(&"hat_beanie")).is_true()


func test_not_json_and_wrong_version() -> void:
	var missing := HllRigData.load_file("res://tests/fixtures/rig/none/rig.json")
	assert_str(HllRigFixture.joined(missing)).contains("file not found")
	var raw := HllRigFixture.raw()
	raw["version"] = 2
	_expect_problem(raw, "version must be 1")
	assert_str(HllRigFixture.joined(HllRigData.parse([1, 2], HllRigFixture.DIR))).contains(
		"not a JSON object"
	)


func test_bad_ids() -> void:
	var raw := HllRigFixture.raw()
	raw["id"] = "Bad Id"
	_expect_problem(raw, "is not lower snake case")


func test_missing_required_bone_for_the_kind() -> void:
	var raw := HllRigFixture.raw()
	var bones: Array = raw["bones"]
	for i in bones.size():
		if bones[i]["name"] == "foot_r":
			bones.remove_at(i)
			break
	_expect_problem(raw, "needs bone 'foot_r'")
	raw = HllRigFixture.raw()
	raw["kind"] = "humanoid"
	_expect_problem(raw, "kind humanoid needs bone 'arm_upper_l'")


func test_unknown_or_late_parent_and_root_count() -> void:
	var raw := HllRigFixture.raw()
	(raw["bones"] as Array).append({"name": "tail", "parent": "nope", "pos": [0, 0]})
	_expect_problem(raw, "parent 'nope' is not a bone declared before it")
	raw = HllRigFixture.raw()
	(raw["bones"] as Array).append({"name": "ghost", "parent": "", "pos": [0, 0]})
	_expect_problem(raw, "exactly one root bone")
	raw = HllRigFixture.raw()
	(raw["bones"] as Array).append({"name": "head", "parent": "root", "pos": [0, 0]})
	_expect_problem(raw, "declared twice")
	raw = HllRigFixture.raw()
	raw["bones"][2]["pos"] = [1]
	_expect_problem(raw, "pos must be [x, y]")


func test_part_on_an_unknown_bone() -> void:
	var raw := HllRigFixture.raw()
	raw["parts"][0]["bone"] = "tail"
	_expect_problem(raw, "bone 'tail' is not a bone")


func test_pivot_outside_the_png() -> void:
	var raw := HllRigFixture.raw()
	raw["parts"][0]["pivot"] = [500, 2]
	_expect_problem(raw, "pivot (500, 2) is outside the 12x30 image")
	raw = HllRigFixture.raw()
	raw["swaps"]["mouth"]["pivot"] = [-1, 0]
	_expect_problem(raw, "is outside the")


func test_missing_file_and_paths_that_leave_the_folder() -> void:
	var raw := HllRigFixture.raw()
	raw["parts"][0]["file"] = "parts/nope.png"
	_expect_problem(raw, "not found")
	for bad in ["../base_baby/parts/leg_l.png", "C:/x.png", "res://x.png", "/x.png"]:
		raw = HllRigFixture.raw()
		raw["parts"][0]["file"] = bad
		_expect_problem(raw, "must be a relative path inside the rig folder")


func test_not_a_png() -> void:
	var raw := HllRigFixture.raw()
	raw["parts"][0]["file"] = "rig.json"
	_expect_problem(raw, "is not a PNG")


func test_files_of_1_mib_or_wider_than_1024_are_refused() -> void:
	DirAccess.make_dir_recursive_absolute(BIG_DIR)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var noise := PackedByteArray()
	noise.resize(700 * 700 * 4)
	for i in noise.size():
		noise[i] = rng.randi() & 0xFF
	var big := Image.create_from_data(700, 700, false, Image.FORMAT_RGBA8, noise)
	big.save_png(BIG_DIR.path_join("big.png"))
	assert_int(FileAccess.get_file_as_bytes(BIG_DIR.path_join("big.png")).size()).is_greater_equal(
		HllRigData.MAX_FILE_BYTES
	)
	var wide := Image.create(1025, 4, false, Image.FORMAT_RGBA8)
	wide.save_png(BIG_DIR.path_join("wide.png"))
	var raw := {
		"version": 1,
		"id": "big",
		"bones": [{"name": "root", "parent": "", "pos": [0, 0]}],
		"parts": [{"id": "a", "bone": "root", "file": "big.png", "pivot": [0, 0]}],
		"anims": {"idle": {"fps": 12, "length": 1}},
	}
	var rig := HllRigData.parse(raw, BIG_DIR)
	assert_str(HllRigFixture.joined(rig)).contains("at least 1 MiB")
	raw["parts"][0]["file"] = "wide.png"
	rig = HllRigData.parse(raw, BIG_DIR)
	assert_str(HllRigFixture.joined(rig)).contains("1025 px wide, over 1024")
	for f in ["big.png", "wide.png"]:
		DirAccess.remove_absolute(BIG_DIR.path_join(f))
	DirAccess.remove_absolute(BIG_DIR)


func test_swap_default_and_unknown_frames() -> void:
	var raw := HllRigFixture.raw()
	raw["swaps"]["eyes"]["default"] = "sleepy"
	_expect_problem(raw, "default 'sleepy' is not one of its frames")
	raw = HllRigFixture.raw()
	raw["anims"]["hurt"]["swaps"]["eyes"] = [[0, "sleepy"]]
	_expect_problem(raw, "swap 'sleepy' of slot 'eyes' is not one of its frames")
	raw = HllRigFixture.raw()
	raw["anims"]["hurt"]["swaps"]["tail"] = [[0, "x"]]
	_expect_problem(raw, "'tail', which is not a swap slot")
	raw = HllRigFixture.raw()
	raw["swaps"]["eyes"]["frames"]["bad"] = "swaps/eyes/missing.png"
	_expect_problem(raw, "not found")


func test_lip_sync_mouth_frames_are_required() -> void:
	var raw := HllRigFixture.raw()
	(raw["swaps"]["mouth"]["frames"] as Dictionary).erase("o")
	raw["anims"]["alert"]["swaps"].erase("mouth")
	_expect_problem(raw, "needs frame 'o' for lip-sync")


func test_bad_keys() -> void:
	var cases := {
		"outside 0 to 23": [[30, 0, [0, 0], 1.0]],
		"must rise": [[4, 0, [0, 0], 1.0], [4, 0, [0, 0], 1.0]],
		"is not [frame, rotation, [dx, dy], scale]": [[0, 0, [0], 1.0]],
	}
	for words: String in cases:
		var raw := HllRigFixture.raw()
		raw["anims"]["idle"]["keys"]["torso"] = cases[words]
		_expect_problem(raw, words)
	var raw := HllRigFixture.raw()
	raw["anims"]["idle"]["keys"]["torso"] = [[0, 0, [0, 0], 0.0]]
	_expect_problem(raw, "is not [frame, rotation, [dx, dy], scale]")
	raw = HllRigFixture.raw()
	raw["anims"]["idle"]["keys"]["tail"] = [[0, 0, [0, 0], 1.0]]
	_expect_problem(raw, "keys name 'tail', which is not a bone")


func test_bad_anim_headers_and_events() -> void:
	var raw := HllRigFixture.raw()
	raw["anims"]["idle"]["fps"] = 0
	_expect_problem(raw, "fps must be a whole number")
	raw = HllRigFixture.raw()
	raw["anims"]["idle"]["length"] = 2.5
	_expect_problem(raw, "length must be a whole number")
	raw = HllRigFixture.raw()
	raw["anims"]["idle"]["loop"] = "yes"
	_expect_problem(raw, "loop and ease must be true or false")
	raw = HllRigFixture.raw()
	raw["anims"]["walk"]["events"] = [[0, "explode"]]
	_expect_problem(raw, "event 'explode' is not hit, step, fx:<id> or sfx:<id>")
	raw = HllRigFixture.raw()
	raw["anims"]["walk"]["events"] = [[99, "step"]]
	_expect_problem(raw, "event frame 99 is outside")


func test_idle_is_required_and_other_gaps_are_listed() -> void:
	var raw := HllRigFixture.raw()
	(raw["anims"] as Dictionary).erase("idle")
	(raw["anims"] as Dictionary).erase("battle_idle")
	_expect_problem(raw, "needs an 'idle' or 'battle_idle' anim")
	raw = HllRigFixture.raw()
	(raw["anims"] as Dictionary).erase("sneak")
	(raw["anims"] as Dictionary).erase("special_spin")
	var rig := HllRigFixture.parse(raw)
	assert_bool(rig.ok()).is_true()
	assert_str(" | ".join(rig.gaps)).contains("missing anim 'sneak'")
	assert_str(" | ".join(rig.gaps)).contains("smear swap")


func test_a_rig_that_draws_nothing() -> void:
	var raw := {
		"version": 1,
		"id": "empty",
		"bones": [{"name": "root", "parent": "", "pos": [0, 0]}],
		"anims": {"idle": {"fps": 12, "length": 1}},
	}
	assert_str(HllRigFixture.joined(HllRigData.parse(raw, HllRigFixture.DIR))).contains(
		"draws nothing"
	)


func test_bad_scale_tint_and_z() -> void:
	var raw := HllRigFixture.raw()
	raw["scale"] = 0
	_expect_problem(raw, "scale must be a number above 0")
	raw = HllRigFixture.raw()
	raw["parts"][0]["tint"] = "purple"
	_expect_problem(raw, "tint 'purple' is not one of")
	raw = HllRigFixture.raw()
	raw["parts"][0]["z"] = 500
	_expect_problem(raw, "z must be a whole number")
