extends GdUnitTestSuite
## The identity engine on the rig: HllCharacterView and HllBabySprite draw a look with the
## age base rig when one ships (here the fixture), and keep the old art when none does.


func _view(look: HllLook = null, with_rig: bool = true) -> HllCharacterView:
	var composer := HllIdentityFixture.shipped()
	composer.warn = func(_message: String) -> void: pass
	var view: HllCharacterView = auto_free(HllCharacterView.new(composer))
	view.auto_advance = false
	if with_rig:
		view.rig_root = HllRigFixture.CHARS
		view.parts_root = HllRigFixture.PARTS
	add_child(view)
	view.show_look(look if look != null else HllLook.default_look())
	return view


func before_test() -> void:
	HllRigLibrary.clear_cache()


func after() -> void:
	HllRigLibrary.clear_cache()


func test_without_a_base_rig_the_old_layers_draw() -> void:
	var view := _view(null, false)
	if HllRigLibrary.base_rig(&"baby") == null:
		assert_bool(view.uses_rig()).is_false()
		assert_int(view.layer_count()).is_equal(view.plan().layers.size())
	var none := _view(null, true)
	none.age = &"teen"  # the fixture has no teen rig
	none.show_look(HllLook.default_look())
	assert_bool(none.uses_rig()).is_false()
	assert_int(none.layer_count()).is_greater(0)


func test_the_look_picks_swap_frames_and_tints() -> void:
	var look := HllLook.default_look().with_part(HllPart.SLOT_HEADWEAR, &"hat_beanie")
	look = look.with_color(&"skin", 2).with_color(&"clothing", 1)
	var view := _view(look)
	assert_bool(view.uses_rig()).is_true()
	assert_int(view.layer_count()).is_equal(0)
	var rig := view.rig()
	assert_str(String(rig.swap_of(&"outfit_torso"))).is_equal(
		String(look.part_id(HllPart.SLOT_OUTFIT))
	)
	assert_str(String(rig.swap_of(&"headwear"))).is_equal("hat_beanie")
	assert_str(String(rig.swap_of(&"hair"))).is_equal("none")
	assert_object(rig.part_sprite(&"torso").self_modulate).is_equal(HllLookColors.color(&"skin", 2))
	assert_object(rig.slot_sprite(&"outfit_torso").self_modulate).is_equal(
		HllLookColors.color(&"clothing", 1)
	)
	# The face part plays the face anim of the same id.
	assert_str(String(rig.face_name)).is_equal(String(look.part_id(HllPart.SLOT_FACE)))


func test_a_part_with_no_drawing_for_the_age_falls_back_to_the_rig_frame() -> void:
	var look := HllLook.default_look().with_part(HllPart.SLOT_HEADWEAR, &"hat_dino")
	var view := _view(look)
	assert_str(String(view.rig().swap_of(&"headwear"))).is_equal("none")
	assert_bool(view.rig().slot_sprite(&"headwear").visible).is_true()


func test_identity_slots_are_named_by_prefix() -> void:
	assert_str(String(HllCharacterView.identity_slot(&"outfit_torso"))).is_equal("outfit")
	assert_str(String(HllCharacterView.identity_slot(&"hair"))).is_equal("hair")
	assert_str(String(HllCharacterView.identity_slot(&"hairline"))).is_equal("")
	assert_str(String(HllCharacterView.identity_slot(&"eyes"))).is_equal("")


func test_poses_play_rig_anims() -> void:
	var view := _view()
	assert_str(String(view.rig().anim_name)).is_equal("idle")
	assert_bool(view.set_pose(HllPose.MOVE)).is_true()
	assert_str(String(view.rig().anim_name)).is_equal("walk")
	assert_bool(view.set_pose(HllPose.ATTACK)).is_true()
	view.advance(0.5)
	assert_int(view.rig().frame()).is_equal(6)
	assert_bool(view.set_pose(&"moonwalk")).is_false()
	assert_str(String(view.pose_id)).is_equal("attack")


func test_the_rig_stands_on_the_canvas_feet_line_and_scales() -> void:
	var view := _view()
	view.set_art_scale(0.5)
	assert_vector(view.rig().position).is_equal(Vector2(0, HllRigLibrary.CANVAS_FEET_Y * 0.5))
	assert_vector(view.rig().scale).is_equal(Vector2(0.5, 0.5))


func test_baby_sprite_uses_the_rig() -> void:
	var sprite: HllBabySprite = auto_free(HllBabySprite.new(HllRigFixture.data()))
	add_child(sprite)
	var rig := sprite.rig()
	assert_object(rig).is_not_null()
	sprite.apply_look({"skin": 1, "onesie": 2, "topper": "hat_beanie", "hair": 0})
	assert_str(String(rig.swap_of(&"headwear"))).is_equal("hat_beanie")
	assert_str(String(rig.swap_of(&"hair"))).is_equal("none")
	assert_object(rig.part_sprite(&"torso").self_modulate).is_equal(Palette.SKIN[1])
	sprite.set_topper("hair_tuft_1", HllBabySprite.HAIR[3])
	assert_str(String(rig.swap_of(&"hair"))).is_equal("hair_tuft_1")
	assert_str(String(rig.swap_of(&"headwear"))).is_equal("none")
	assert_object(rig.slot_sprite(&"hair").self_modulate).is_equal(HllBabySprite.HAIR[3])
	assert_str(sprite.topper()).is_equal("hair_tuft_1")
	sprite.set_face("scared")
	assert_str(String(rig.face_name)).is_equal("face_scared")
	assert_str(String(rig.swap_of(&"mouth"))).is_equal("frown")
