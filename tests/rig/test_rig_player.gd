extends GdUnitTestSuite
## HllRig: stepped playback with held keys, loops and one-shots, events once per pass,
## swaps, the face layer, lip-sync, flip, tint, hit flash and squash and stretch.
## Time is driven with fixed steps; no real clock.

const STEP: float = 1.0 / 60.0

var _events: Array = []


func _rig() -> HllRig:
	var rig: HllRig = auto_free(HllRig.new(HllRigFixture.data()))
	rig.auto_advance = false
	add_child(rig)
	_events = []
	rig.on_event.connect(func(e: StringName, a: StringName) -> void: _events.append([a, e]))
	return rig


func _offset(rig: HllRig, bone: StringName) -> Vector2:
	return rig.bone_node(bone).position - rig.data.bones[rig.data.bone_index[bone]].pos


## Advances to the start of anim frame `f` (12 fps) from frame 0.
func _to_frame(rig: HllRig, f: int) -> void:
	rig.advance(float(f) / 12.0 - rig.elapsed)


func test_it_starts_in_idle_and_builds_one_node_per_bone_and_piece() -> void:
	var rig := _rig()
	assert_str(String(rig.anim_name)).is_equal("idle")
	assert_int(rig.draw_names().size()).is_equal(rig.data.draw_order.size())
	for bone in rig.data.bones:
		assert_object(rig.bone_node(bone.name)).is_not_null()
	# The skeleton mirrors the bone hierarchy.
	assert_object(rig.bone_node(&"hand_r").get_parent()).is_same(rig.bone_node(&"arm_r"))


func test_keys_hold_until_the_next_key() -> void:
	var rig := _rig()
	for f in range(0, 12):
		_to_frame(rig, f)
		assert_vector(_offset(rig, &"torso")).is_equal(Vector2.ZERO)
	_to_frame(rig, 12)
	assert_vector(_offset(rig, &"torso")).is_equal_approx(Vector2(0, -2), Vector2(0.001, 0.001))
	# Squash and stretch is a scale key.
	assert_vector(rig.bone_node(&"torso").scale).is_equal_approx(
		Vector2(1.04, 0.96), Vector2(0.001, 0.001)
	)
	assert_float(rig.bone_node(&"head").rotation_degrees).is_equal_approx(3.0, 0.001)


func test_the_pose_changes_only_on_whole_anim_frames() -> void:
	var rig := _rig()
	_to_frame(rig, 11)
	var before := _offset(rig, &"torso")
	rig.advance(1.0 / 12.0 * 0.9)
	assert_vector(_offset(rig, &"torso")).is_equal(before)
	assert_int(rig.frame()).is_equal(11)
	rig.advance(1.0 / 12.0 * 0.11)
	assert_int(rig.frame()).is_equal(12)


func test_an_eased_anim_inbetweens_on_anim_frames() -> void:
	var rig := _rig()
	rig.play(&"battle_idle")
	_to_frame(rig, 3)
	# smoothstep(0.5) = 0.5 of the way from 0 to -4.
	assert_float(_offset(rig, &"torso").y).is_equal_approx(-2.0, 0.001)
	_to_frame(rig, 9)
	# A loop eases from its last key back to its first.
	assert_float(_offset(rig, &"torso").y).is_equal_approx(-2.0, 0.001)
	rig.play(&"battle_idle", true)
	_to_frame(rig, 6)
	assert_float(_offset(rig, &"torso").y).is_equal_approx(-4.0, 0.001)


func test_a_loop_wraps_and_a_one_shot_holds_its_last_frame() -> void:
	var rig := _rig()
	rig.play(&"walk")
	_to_frame(rig, 13)
	assert_int(rig.frame()).is_equal(1)
	assert_bool(rig.is_finished()).is_false()
	var finished: Array = []
	rig.anim_finished.connect(func(a: StringName) -> void: finished.append(a))
	rig.play(&"interact")
	_to_frame(rig, 11)
	assert_bool(rig.is_finished()).is_false()
	_to_frame(rig, 40)
	assert_int(rig.frame()).is_equal(11)
	assert_bool(rig.is_finished()).is_true()
	rig.advance(2.0)
	assert_array(finished).is_equal([&"interact"])
	# The last key (frame 10) is held.
	assert_vector(_offset(rig, &"torso")).is_equal(Vector2.ZERO)


func test_play_is_idempotent_unless_restarted_and_unknown_anims_are_refused() -> void:
	var rig := _rig()
	rig.play(&"walk")
	_to_frame(rig, 5)
	rig.play(&"walk")
	assert_int(rig.frame()).is_equal(5)
	rig.play(&"walk", true)
	assert_int(rig.frame()).is_equal(0)
	assert_bool(rig.play(&"moonwalk")).is_false()
	assert_str(String(rig.anim_name)).is_equal("walk")


func test_events_fire_once_per_pass() -> void:
	var rig := _rig()
	rig.play(&"walk")
	# frame 0 fires on play.
	assert_array(_events).is_equal([[&"walk", &"step"]])
	for i in 120:  # two seconds = two passes of 12 frames at 12 fps
		rig.advance(STEP)
	var steps := _events.filter(func(e: Array) -> bool: return e[1] == &"step").size()
	# Frames 0 and 6 of each pass: passes at 0..23 plus frame 24 (third pass start).
	assert_int(steps).is_equal(5)
	_events.clear()
	rig.play(&"attack")
	rig.advance(10.0)
	assert_array(_events).is_equal([[&"attack", &"hit"], [&"attack", &"fx:hit_light"]])


func test_a_long_step_fires_every_frame_it_skips() -> void:
	var rig := _rig()
	rig.play(&"walk")
	_events.clear()
	rig.advance(1.0)  # frames 1..12: step at 6 and 12 (next pass frame 0)
	assert_int(_events.size()).is_equal(2)


func test_swaps_follow_the_anim_and_the_base_frame() -> void:
	var rig := _rig()
	assert_str(String(rig.swap_of(&"smear_arm_r"))).is_equal("off")
	rig.play(&"attack")
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("wide")
	_to_frame(rig, 5)
	assert_str(String(rig.swap_of(&"smear_arm_r"))).is_equal("blur")
	_to_frame(rig, 7)
	assert_str(String(rig.swap_of(&"smear_arm_r"))).is_equal("off")
	rig.play(&"idle")
	assert_bool(rig.set_swap(&"outfit_torso", &"outfit_pajamas")).is_true()
	assert_str(String(rig.swap_of(&"outfit_torso"))).is_equal("outfit_pajamas")
	assert_object(rig.slot_sprite(&"outfit_torso").texture).is_not_null()
	assert_bool(rig.set_swap(&"outfit_torso", &"tutu")).is_false()
	assert_bool(rig.set_swap(&"tail", &"x")).is_false()
	rig.set_slot_visible(&"headwear", false)
	assert_bool(rig.slot_sprite(&"headwear").visible).is_false()


func test_the_face_layer_mixes_over_the_body_anim() -> void:
	var rig := _rig()
	rig.play(&"walk")
	rig.play_face(&"face_happy")
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("smile")
	assert_str(String(rig.swap_of(&"eyes"))).is_equal("happy")
	# Body bones keep moving under the face.
	_to_frame(rig, 6)
	assert_float(rig.bone_node(&"leg_l").rotation_degrees).is_equal_approx(-20.0, 0.001)
	# A face anim with bone keys adds to the body pose.
	rig.play(&"idle", true)
	rig.play_face(&"face_nod")
	rig.advance(4.0 / 12.0)
	assert_vector(_offset(rig, &"head")).is_equal_approx(Vector2(0, 3), Vector2(0.001, 0.001))
	rig.play_face(&"")
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("closed")
	assert_bool(rig.play_face(&"face_nope")).is_false()


func test_lip_sync_drives_the_mouth_over_everything() -> void:
	var rig := _rig()
	rig.play_face(&"face_happy")
	var visemes := [[0.0, "open"], [0.2, "o"], [0.4, "closed"]]
	assert_bool(rig.lip_sync(visemes)).is_true()
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("open")
	rig.advance(0.1)
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("open")
	rig.advance(0.15)
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("o")
	assert_bool(rig.is_speaking()).is_true()
	rig.advance(0.2)
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("closed")
	rig.advance(0.2)
	assert_bool(rig.is_speaking()).is_false()
	# Released: the face anim's mouth is back.
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("smile")


func test_lip_sync_refuses_bad_lists() -> void:
	var rig := _rig()
	assert_bool(rig.lip_sync([[0.0, "shout"]])).is_false()
	assert_bool(rig.lip_sync([[0.3, "open"], [0.1, "o"]])).is_false()
	assert_bool(rig.lip_sync([])).is_false()
	assert_bool(rig.lip_sync([["x", "open"]])).is_false()
	assert_bool(rig.is_speaking()).is_false()


func test_flip_mirrors_the_rig() -> void:
	var rig := _rig()
	var right := rig.bone_transform(&"arm_r").origin
	assert_float(right.x).is_greater(0.0)
	rig.set_flip(true)
	assert_bool(rig.is_flipped()).is_true()
	var flipped := rig.bone_transform(&"arm_r").origin
	assert_float(flipped.x).is_equal_approx(-right.x, 0.001)
	assert_float(flipped.y).is_equal_approx(right.y, 0.001)
	rig.set_flip(false)
	assert_float(rig.bone_transform(&"arm_r").origin.x).is_equal_approx(right.x, 0.001)


func test_tint_by_part_and_by_identity_role() -> void:
	var rig := _rig()
	var skin := Color("#c68642")
	assert_int(rig.set_role_tint(&"skin", skin)).is_equal(7)
	assert_object(rig.part_sprite(&"torso").self_modulate).is_equal(skin)
	assert_object(rig.part_sprite(&"head").self_modulate).is_equal(Color.WHITE)
	assert_int(rig.set_role_tint(&"clothing", Color.RED)).is_equal(2)
	assert_object(rig.slot_sprite(&"outfit_torso").self_modulate).is_equal(Color.RED)
	assert_bool(rig.set_tint(&"head", Color.BLUE)).is_true()
	assert_object(rig.part_sprite(&"head").self_modulate).is_equal(Color.BLUE)
	assert_bool(rig.set_tint(&"tail", Color.BLUE)).is_false()


func test_hit_flash_fades_and_clears_the_material() -> void:
	var rig := _rig()
	rig.flash(0.2, Color.WHITE)
	assert_float(rig.flash_amount()).is_equal(1.0)
	assert_object(rig.material).is_not_null()
	assert_bool(rig.part_sprite(&"torso").use_parent_material).is_true()
	rig.advance(0.1)
	assert_float(rig.flash_amount()).is_equal_approx(0.5, 0.001)
	rig.advance(0.2)
	assert_float(rig.flash_amount()).is_equal(0.0)
	assert_object(rig.material).is_null()


func test_a_part_hangs_from_its_pivot_on_its_bone() -> void:
	var rig := _rig()
	rig.stop()
	var torso: HllRigData.Piece = null
	for p in rig.data.parts:
		if p.id == &"torso":
			torso = p
	var at := rig.part_point(&"torso", torso.pivot)
	assert_vector(at).is_equal_approx(rig.bone_transform(&"torso").origin, Vector2(0.001, 0.001))
	# Rest pose: torso bone = hips (0,-40) + (0,-4).
	assert_vector(at).is_equal_approx(Vector2(0, -44), Vector2(0.001, 0.001))
	# A rotated parent carries its child: ko lays the hips down 90 degrees.
	rig.play(&"ko")
	rig.advance(1.0)
	var hips := rig.bone_transform(&"hips")
	var torso_at := rig.bone_transform(&"torso").origin
	assert_vector(torso_at).is_equal_approx(hips * Vector2(0, -4), Vector2(0.001, 0.001))
	assert_float(torso_at.x).is_greater(hips.origin.x)
