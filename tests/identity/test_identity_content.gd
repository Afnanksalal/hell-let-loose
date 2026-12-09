extends GdUnitTestSuite
## The shipped parts and poses, and what the catalogue check says about content that is
## wrong. The check runs inside HllContent.check, so the smoke test fails on any of these.


func _problems_of(parts: Array[HllPart], with_poses: bool = true) -> Array[String]:
	return HllIdentityCatalog.validate(HllIdentityFixture.registry_of(parts, with_poses))


func _has_problem(problems: Array[String], needle: String) -> bool:
	for line in problems:
		if line.contains(needle):
			return true
	return false


# --- shipped content ----------------------------------------------------------------


func test_the_shipped_identity_content_is_valid() -> void:
	assert_array(HllIdentityCatalog.validate(HllContent.shared())).is_empty()
	assert_array(HllContent.check()).is_empty()


func test_every_required_slot_and_the_default_look_exist() -> void:
	var composer := HllIdentityFixture.shipped()
	for slot in HllPart.REQUIRED_SLOTS:
		assert_bool(composer.parts_in_slot(slot).is_empty()).is_false()
	assert_bool(composer.check(HllLook.default_look()).ok()).is_true()


func test_there_are_enough_parts_to_tell_players_apart() -> void:
	var composer := HllIdentityFixture.shipped()
	assert_int(composer.parts_in_slot(HllPart.SLOT_BODY).size()).is_greater_equal(2)
	assert_int(composer.parts_in_slot(HllPart.SLOT_FACE).size()).is_greater_equal(4)
	assert_int(composer.parts_in_slot(HllPart.SLOT_OUTFIT).size()).is_greater_equal(2)
	assert_int(composer.parts_in_slot(HllPart.SLOT_HAIR).size()).is_greater_equal(3)
	assert_int(composer.parts_in_slot(HllPart.SLOT_HEADWEAR).size()).is_greater_equal(3)


func test_every_part_is_drawn_by_a_base_rig_and_has_a_localized_name() -> void:
	var registry := HllContent.shared()
	var locale := HllContent.locale()
	for id in registry.ids(HllIdentityCatalog.KIND_PART):
		var part: HllPart = registry.get_resource(HllIdentityCatalog.KIND_PART, id)
		assert_str(locale.text(HllRegistry.loc_key(&"part", id, "name"), "")).is_equal(
			part.display_name
		)
		(
			assert_bool(HllIdentityCatalog.drawn_on_rig(part))
			. override_failure_message(String(id))
			. is_true()
		)


func test_the_four_poses_exist_and_stay_inside_their_limits() -> void:
	var registry := HllContent.shared()
	for id in HllPose.REQUIRED:
		var pose := registry.get_resource(HllIdentityCatalog.KIND_POSE, id) as HllPose
		assert_object(pose).is_not_null()
		assert_array(pose.problems()).is_empty()


func test_every_part_can_be_worn_in_some_allowed_character() -> void:
	var composer := HllIdentityFixture.shipped()
	for id in HllContent.shared().ids(HllIdentityCatalog.KIND_PART):
		var seed_look := HllLook.new()
		var part := composer.part_of(id)
		seed_look.parts[part.slot] = id
		var complete := composer.complete(seed_look)
		assert_object(complete).is_not_null()
		assert_bool(composer.check(complete).ok()).is_true()


# --- bad content is reported --------------------------------------------------------


func test_a_clean_minimal_catalogue_has_only_the_missing_poses() -> void:
	var problems := _problems_of(HllIdentityFixture.defaults(), false)
	assert_int(problems.size()).is_equal(HllPose.REQUIRED.size())
	for line in problems:
		assert_str(line).contains("is required and missing")


func test_a_missing_default_part_is_reported() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.pop_front()
	var problems := _problems_of(parts)
	assert_bool(_has_problem(problems, "default body")).is_true()
	assert_bool(_has_problem(problems, "slot 'body': has no part")).is_true()


func test_a_part_no_base_rig_draws_is_reported() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.append(
		HllIdentityFixture.part(
			&"hat_ghost", HllPart.SLOT_HEADWEAR, [], [], [], &"art_that_is_gone"
		)
	)
	var problems := _problems_of(parts)
	assert_bool(_has_problem(problems, "part 'hat_ghost': no base rig draws it")).is_true()
	assert_bool(_has_problem(problems, "part 'hat_beanie'")).is_false()


func test_a_rule_that_names_a_tag_nobody_has_is_reported() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.append(
		HllIdentityFixture.part(&"hat_a", HllPart.SLOT_HEADWEAR, [], [&"no_such_tag"], [&"nothing"])
	)
	var problems := _problems_of(parts)
	assert_bool(_has_problem(problems, "blocks tag 'no_such_tag'")).is_true()
	assert_bool(_has_problem(problems, "requires tag 'nothing'")).is_true()
	assert_bool(_has_problem(problems, "part 'hat_a': cannot be worn")).is_true()


func test_a_part_that_every_other_part_forbids_is_reported() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.append(HllIdentityFixture.part(&"hat_x", HllPart.SLOT_HEADWEAR, [&"x"], [], [&"y"]))
	parts.append(HllIdentityFixture.part(&"hair_y", HllPart.SLOT_HAIR, [&"y"], [&"x"]))
	var problems := _problems_of(parts)
	(
		assert_bool(_has_problem(problems, "part 'hat_x': cannot be worn in any allowed character"))
		. is_true()
	)
	assert_bool(_has_problem(problems, "part 'hair_y': cannot be worn")).is_false()


func test_a_part_with_a_bad_slot_layer_or_anchor_is_reported() -> void:
	var broken := HllIdentityFixture.part(&"hat_bad", HllPart.SLOT_HEADWEAR)
	broken.slot = &"feet"
	var no_layers := HllIdentityFixture.part(&"hat_empty", HllPart.SLOT_HEADWEAR)
	no_layers.layers.clear()
	var anchored := HllIdentityFixture.part(&"hat_anchor", HllPart.SLOT_HEADWEAR)
	anchored.anchors[&"head"] = Vector2.ONE
	var parts := HllIdentityFixture.defaults()
	parts.append_array([broken, no_layers, anchored])
	var problems := _problems_of(parts)
	assert_bool(_has_problem(problems, "part 'hat_bad': slot 'feet' is not a slot")).is_true()
	assert_bool(_has_problem(problems, "part 'hat_empty': needs 1 to")).is_true()
	assert_bool(_has_problem(problems, "part 'hat_anchor': only a body defines anchors")).is_true()


func test_a_body_must_define_every_anchor() -> void:
	var body := HllIdentityFixture.part(&"body_baby", HllPart.SLOT_BODY)
	body.anchors.erase(&"crown")
	assert_bool(_has_problem(body.problems(), "anchor 'crown'")).is_true()


func test_layer_values_outside_their_limits_are_reported() -> void:
	var layer := HllPartLayer.new()
	layer.art = &"Bad Art"
	layer.z = 100
	layer.attach = &"elbow"
	layer.offset = Vector2(500, 0)
	layer.scale = Vector2(0.0, 1.0)
	layer.tint = &"purple"
	layer.group = &"leg"
	var text := " | ".join(layer.problems())
	for needle in [
		"art id", "z 100", "attach 'elbow'", "offset", "scale", "tint 'purple'", "group 'leg'"
	]:
		assert_str(text).contains(needle)
	layer.offset = Vector2(NAN, 0)
	assert_bool(_has_problem(layer.problems(), "offset")).is_true()


func test_a_part_cannot_block_its_own_tag_or_use_a_bad_tag() -> void:
	var part := HllIdentityFixture.part(&"hat_self", HllPart.SLOT_HEADWEAR, [&"t"], [&"t"])
	assert_bool(_has_problem(part.problems(), "blocks its own tag")).is_true()
	part.tags = [&"Not Snake"]
	assert_bool(_has_problem(part.problems(), "not lower snake case")).is_true()


func test_two_parts_with_one_id_are_a_conflict_and_neither_is_used() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.append(HllIdentityFixture.part(&"hat_twin", HllPart.SLOT_HEADWEAR))
	parts.append(HllIdentityFixture.part(&"hat_twin", HllPart.SLOT_HEADWEAR))
	var registry := HllIdentityFixture.registry_of(parts)
	assert_bool(registry.has(HllIdentityCatalog.KIND_PART, &"hat_twin")).is_false()
	assert_bool(_has_problem(registry.validate(), "hat_twin")).is_true()


func test_a_pose_that_pulls_the_head_off_the_body_is_reported() -> void:
	var pose := HllIdentityFixture.pose(&"idle")
	pose.keys[1].head_offset = Vector2(0, -60)
	pose.keys[1].torso_rotation = 45.0
	pose.keys[1].head_scale = Vector2(3, 3)
	pose.duration_sec = 0.0
	var text := " | ".join(pose.problems())
	for needle in ["head leaves the torso", "rotation is past", "scale is outside", "duration"]:
		assert_str(text).contains(needle)


func test_pose_keys_must_rise_and_a_loop_must_end_where_it_starts() -> void:
	var pose := HllIdentityFixture.pose(&"idle")
	pose.keys[1].time = 0.0
	assert_bool(_has_problem(pose.problems(), "time must rise")).is_true()
	var loop := HllIdentityFixture.pose(&"move")
	loop.keys[2].torso_offset = Vector2(0, 5)
	assert_bool(_has_problem(loop.problems(), "must end where it starts")).is_true()
	loop.loop = false
	assert_array(loop.problems()).is_empty()
	var short := HllIdentityFixture.pose(&"idle", 3)
	short.keys[2].time = 0.9
	assert_bool(_has_problem(short.problems(), "start at time 0 and end at time 1")).is_true()
	short.keys.resize(1)
	assert_bool(_has_problem(short.problems(), "needs 2 to")).is_true()
