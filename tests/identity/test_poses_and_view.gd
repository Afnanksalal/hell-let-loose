extends GdUnitTestSuite
## Poses as data and the view that draws a plan with them. Idle, move, interact and attack
## are checked on every kind of body and part, with fixed time steps and no real clock.

const SAMPLE_STEPS: int = 12
## Half the art canvas: a layer centre beyond this is outside the picture.
const HALF_CANVAS: float = 128.0


## These tests check the layered fallback art, which draws when no rig ships.
func before_test() -> void:
	HllCharacterView.default_rig_root = "res://tests/fixtures/no_rigs"


func after_test() -> void:
	HllCharacterView.default_rig_root = HllRigLibrary.CHAR_DIR


func _pose(id: StringName) -> HllPose:
	return HllContent.shared().get_resource(HllIdentityCatalog.KIND_POSE, id) as HllPose


func _view(look: HllLook = null) -> HllCharacterView:
	var composer := HllIdentityFixture.shipped()
	composer.warn = func(_message: String) -> void: pass
	var view: HllCharacterView = auto_free(HllCharacterView.new(composer))
	view.auto_advance = false
	add_child(view)
	view.show_look(look if look != null else HllLook.default_look())
	return view


# --- the pose data ------------------------------------------------------------------


func test_a_pose_starts_and_a_loop_ends_at_rest() -> void:
	for id in [HllPose.IDLE, HllPose.MOVE]:
		var pose := _pose(id)
		var start := pose.sample(0.0)
		var end := pose.sample(pose.duration_sec - 0.0001)
		(
			assert_float((start["torso"]["offset"] as Vector2).distance_to(end["torso"]["offset"]))
			. is_less(0.05)
		)
		(
			assert_float((start["head"]["offset"] as Vector2).distance_to(end["head"]["offset"]))
			. is_less(0.05)
		)


func test_a_loop_repeats_and_a_one_shot_holds_its_last_key() -> void:
	var loop := _pose(HllPose.MOVE)
	var shot := _pose(HllPose.ATTACK)
	for t in [0.0, 0.07, 0.2, 0.45]:
		var now := loop.sample(t)
		var later := loop.sample(t + loop.duration_sec * 3.0)
		(
			assert_float((now["torso"]["offset"] as Vector2).distance_to(later["torso"]["offset"]))
			. is_less(0.001)
		)
		assert_float(float(now["head"]["rotation"])).is_equal_approx(
			float(later["head"]["rotation"]), 0.001
		)
	assert_dict(shot.sample(shot.duration_sec)).is_equal(shot.sample(shot.duration_sec * 9.0))
	assert_dict(shot.sample(-1.0)).is_equal(shot.sample(0.0))


func test_sampling_blends_between_keys() -> void:
	var idle := _pose(HllPose.IDLE)
	var bottom := idle.sample(idle.duration_sec * 0.5)["torso"]["offset"] as Vector2
	var quarter := idle.sample(idle.duration_sec * 0.25)["torso"]["offset"] as Vector2
	assert_float(bottom.y).is_equal_approx(-3.0, 0.001)
	assert_float(quarter.y).is_equal_approx(-1.5, 0.001)


func test_a_pose_without_keys_samples_as_rest() -> void:
	var empty := HllPose.new()
	var rest := empty.sample(1.0)
	assert_that(rest["torso"]["offset"]).is_equal(Vector2.ZERO)
	assert_that(rest["head"]["scale"]).is_equal(Vector2.ONE)


func test_the_attack_is_readable_beside_the_idle() -> void:
	var reach := func(pose: HllPose) -> float:
		var best := 0.0
		for i in SAMPLE_STEPS * 4 + 1:
			var sampled := pose.sample(pose.duration_sec * float(i) / float(SAMPLE_STEPS * 4))
			best = maxf(best, (sampled["head"]["offset"] as Vector2).length())
		return best
	assert_float(reach.call(_pose(HllPose.ATTACK))).is_greater(12.0)
	assert_float(reach.call(_pose(HllPose.INTERACT))).is_greater(6.0)
	assert_float(reach.call(_pose(HllPose.IDLE))).is_less(6.0)
	assert_float(reach.call(_pose(HllPose.ATTACK))).is_greater(reach.call(_pose(HllPose.MOVE)))


func test_every_shipped_pose_stays_inside_the_limits_at_every_step() -> void:
	for id in HllPose.REQUIRED:
		var pose := _pose(id)
		for i in SAMPLE_STEPS * 4 + 1:
			var sampled := pose.sample(pose.duration_sec * float(i) / float(SAMPLE_STEPS * 4))
			var torso: Dictionary = sampled["torso"]
			var head: Dictionary = sampled["head"]
			var gap := ((head["offset"] as Vector2) - (torso["offset"] as Vector2)).length()
			assert_float(gap).is_less_equal(HllPose.MAX_HEAD_REACH + 0.001)
			assert_float(absf(float(head["rotation"]))).is_less_equal(HllPose.MAX_ROTATION + 0.001)
			assert_float(absf(float(torso["rotation"]))).is_less_equal(HllPose.MAX_ROTATION + 0.001)


# --- every pose on every kind of character ------------------------------------------


func test_property_no_pose_pushes_a_layer_out_of_the_canvas_or_off_its_body() -> void:
	var composer := HllIdentityFixture.shipped()
	var seed_value := HllFuzz.env_seed(31)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in HllFuzz.env_iterations(80):
		var look := composer.random_look(rng)
		var plan := composer.build(look).plan
		for id in HllPose.REQUIRED:
			var pose := _pose(id)
			for step in SAMPLE_STEPS + 1:
				var sampled := pose.sample(pose.duration_sec * float(step) / float(SAMPLE_STEPS))
				var where := "seed %d iteration %d pose %s step %d" % [seed_value, i, id, step]
				for layer in plan.layers:
					var group: Dictionary = sampled[String(layer.group)]
					var at := layer.position + (group["offset"] as Vector2)
					assert_float(absf(at.x)).override_failure_message(where).is_less_equal(
						HALF_CANVAS
					)
					assert_float(absf(at.y)).override_failure_message(where).is_less_equal(
						HALF_CANVAS
					)
				var torso := plan.layers[0]
				var head := plan.layer_for(look.part_id(&"body"), &"baby_head")
				var apart := (
					(
						(head.position + (sampled["head"]["offset"] as Vector2))
						- (torso.position + (sampled["torso"]["offset"] as Vector2))
					)
					. length()
				)
				(
					assert_float(apart - head.position.distance_to(torso.position))
					. override_failure_message(where)
					. is_less_equal(HllPose.MAX_HEAD_REACH + 0.001)
				)


# --- the view -----------------------------------------------------------------------


func test_the_view_makes_one_sprite_per_layer_in_plan_order() -> void:
	var view := _view()
	var plan := view.plan()
	assert_int(view.layer_count()).is_equal(plan.layers.size())
	for i in plan.layers.size():
		var sprite := view.sprite_at(i)
		assert_object(sprite.texture).is_not_null()
		assert_that(sprite.modulate).is_equal(plan.layers[i].tint)
		assert_object(sprite.get_parent()).is_same(view)
		assert_int(sprite.get_index()).is_equal(i)
	assert_object(view.sprite_at(-1)).is_null()
	assert_object(view.sprite_at(99)).is_null()


func test_showing_a_new_look_replaces_the_sprites() -> void:
	var view := _view()
	var first := view.layer_count()
	var built := view.show_look(
		HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_color(&"skin", 3)
	)
	await get_tree().process_frame
	assert_bool(built.ok()).is_true()
	assert_int(view.layer_count()).is_equal(first + 1)
	assert_int(view.get_child_count()).is_equal(first + 1)
	assert_that(view.sprite_at(0).modulate).is_equal(Palette.SKIN[3])


func test_the_view_repairs_a_look_it_cannot_draw_and_keeps_going() -> void:
	var view := _view()
	var built := view.show_look(HllLook.default_look().with_part(&"outfit", &"outfit_removed"))
	assert_bool(built.repairs.is_empty()).is_false()
	assert_int(view.layer_count()).is_equal(5)
	assert_str(view.built.plan.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_a_pose_moves_the_head_group_and_the_torso_group_apart() -> void:
	var view := _view()
	var rest_body := view.sprite_at(0).position
	var rest_head := view.sprite_at(2).position
	assert_bool(view.set_pose(HllPose.ATTACK)).is_true()
	view.advance(_pose(HllPose.ATTACK).duration_sec * 0.55)
	assert_that(view.sprite_at(0).position).is_not_equal(rest_body)
	assert_that(view.sprite_at(2).position).is_not_equal(rest_head)
	assert_float(view.sprite_at(2).position.x - view.sprite_at(0).position.x).is_greater(
		rest_head.x - rest_body.x + 3.0
	)
	assert_float(view.sprite_at(2).rotation_degrees).is_greater(5.0)


func test_the_same_steps_give_the_same_picture() -> void:
	var a := _view()
	var b := _view()
	for view in [a, b]:
		view.set_pose(HllPose.MOVE)
		for i in 7:
			view.advance(0.05)
	for i in a.layer_count():
		assert_that(a.sprite_at(i).position).is_equal(b.sprite_at(i).position)
		assert_float(a.sprite_at(i).rotation).is_equal(b.sprite_at(i).rotation)


func test_an_unknown_pose_changes_nothing_and_time_never_runs_backwards() -> void:
	var view := _view()
	view.set_pose(HllPose.INTERACT)
	view.advance(0.2)
	var at := view.elapsed
	assert_bool(view.set_pose(&"dance")).is_false()
	assert_str(view.pose_id).is_equal("interact")
	assert_float(view.elapsed).is_equal(at)
	view.advance(-5.0)
	assert_float(view.elapsed).is_equal(at)


func test_the_view_without_the_pose_data_still_draws_at_rest() -> void:
	var composer := HllComposer.new(HllIdentityFixture.registry_of(HllIdentityFixture.defaults()))
	var view: HllCharacterView = auto_free(HllCharacterView.new(composer))
	view.auto_advance = false
	add_child(view)
	view.show_look(HllLook.default_look())
	view.advance(1.0)
	assert_int(view.layer_count()).is_equal(3)
	assert_that(view.sprite_at(0).rotation).is_equal(0.0)


func test_art_with_no_file_draws_a_placeholder_and_the_rest_still_draws() -> void:
	var parts := HllIdentityFixture.defaults()
	parts.append(
		HllIdentityFixture.part(
			&"hat_ghost", HllPart.SLOT_HEADWEAR, [], [], [], &"art_that_is_gone"
		)
	)
	var composer := HllComposer.new(HllIdentityFixture.registry_of(parts))
	var view: HllCharacterView = auto_free(HllCharacterView.new(composer))
	view.auto_advance = false
	add_child(view)
	var built := view.show_look(HllLook.default_look().with_part(&"headwear", &"hat_ghost"))
	assert_bool(built.ok()).is_true()
	assert_int(view.layer_count()).is_equal(4)
	var ghost := view.sprite_at(3).texture
	assert_object(ghost).is_not_null()
	assert_int(ghost.get_width()).is_equal(int(HllCharacterView.CANVAS * HllHouseArt.RES))
	assert_object(HllCharacterView.texture_for(&"art_that_is_gone", 1.0)).is_not_null()


func test_the_art_scale_changes_texture_size_and_layer_positions() -> void:
	var view := _view(HllLook.default_look().with_part(&"body", &"body_chunky"))
	var small := view.sprite_at(2).position
	var width := view.sprite_at(2).texture.get_width()
	view.set_art_scale(2.0)
	assert_int(view.sprite_at(2).texture.get_width()).is_equal(width * 2)
	assert_that(view.sprite_at(2).position).is_equal(small * 2.0)


func test_the_view_advances_itself_only_when_asked_to() -> void:
	var view := _view()
	view._process(0.5)
	assert_float(view.elapsed).is_equal(0.0)
	view.auto_advance = true
	view._process(0.5)
	assert_float(view.elapsed).is_equal(0.5)
