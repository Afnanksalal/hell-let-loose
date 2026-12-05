extends GdUnitTestSuite
## HllComposer: strict builds, refusals with reasons, graceful repair and the picker's
## answers, on the shipped parts and on small content made in code.

const CODE := HllComposer.Code


func _composer() -> HllComposer:
	return HllIdentityFixture.shipped()


func _codes(checked: HllComposer.Checked) -> Array[int]:
	var out: Array[int] = []
	for problem in checked.problems:
		out.append(problem.code)
	return out


func _quiet(composer: HllComposer) -> Array[String]:
	var seen: Array[String] = []
	composer.warn = func(message: String) -> void: seen.append(message)
	return seen


# --- strict build -------------------------------------------------------------------


func test_the_default_look_builds_in_layer_order() -> void:
	var built := _composer().build(HllLook.default_look())
	assert_bool(built.ok()).is_true()
	assert_array(built.plan.art_ids()).is_equal(
		[&"baby_body", &"baby_onesie", &"baby_head", &"skin_shading", &"baby_face_happy"]
	)
	var z_values: Array[int] = []
	for layer in built.plan.layers:
		z_values.append(layer.z)
	var sorted := z_values.duplicate()
	sorted.sort()
	assert_array(z_values).is_equal(sorted)


func test_a_full_look_puts_hair_over_the_face_and_the_hat_over_the_hair() -> void:
	var look := (
		HllLook
		. default_look()
		. with_part(&"hair", &"hair_tuft_1")
		. with_part(&"headwear", &"hat_bow")
		. with_part(&"outfit", &"outfit_pajamas")
	)
	var built := _composer().build(look)
	assert_bool(built.ok()).is_true()
	assert_array(built.plan.art_ids()).is_equal(
		[
			&"baby_body",
			&"baby_pajamas",
			&"baby_head",
			&"skin_shading",
			&"baby_face_happy",
			&"hair_tuft_1",
			&"hat_bow"
		]
	)


func test_layers_take_their_colour_from_the_look() -> void:
	var look := (
		HllLook
		. default_look()
		. with_part(&"hair", &"hair_tuft_2")
		. with_color(&"skin", 2)
		. with_color(&"clothing", 5)
		. with_color(&"hair", 3)
	)
	var plan := _composer().build(look).plan
	assert_that(plan.layer_for(&"body_baby", &"baby_body").tint).is_equal(Palette.SKIN[2])
	assert_that(plan.layer_for(&"body_baby", &"baby_head").tint).is_equal(Palette.SKIN[2])
	assert_that(plan.layer_for(&"outfit_onesie").tint).is_equal(Palette.ONESIE[5])
	assert_that(plan.layer_for(&"hair_tuft_2").tint).is_equal(HllLookColors.HAIR[3])
	assert_that(plan.layer_for(&"face_happy").tint).is_equal(Color.WHITE)


func test_a_body_places_head_parts_at_its_own_anchors() -> void:
	var slim := _composer().build(HllLook.default_look().with_part(&"hair", &"hair_tuft_1")).plan
	var wide := (
		_composer()
		. build(
			HllLook.default_look().with_part(&"body", &"body_chunky").with_part(
				&"hair", &"hair_tuft_1"
			)
		)
		. plan
	)
	var slim_tuft := slim.layer_for(&"hair_tuft_1").position
	var wide_tuft := wide.layer_for(&"hair_tuft_1").position
	assert_that(wide_tuft).is_not_equal(slim_tuft)
	assert_float(wide_tuft.y - slim_tuft.y).is_equal_approx(2.0, 0.001)
	assert_that(wide.layer_for(&"body_chunky", &"baby_body").scale).is_equal(Vector2(1.12, 1.0))


func test_building_is_deterministic() -> void:
	var look := HllLook.default_look().with_part(&"headwear", &"hat_beanie")
	var a := _composer().build(look).plan
	var b := _composer().build(look).plan
	assert_array(a.art_ids()).is_equal(b.art_ids())
	assert_str(a.look.signature()).is_equal(b.look.signature())


# --- refusals -----------------------------------------------------------------------


func test_a_hood_that_covers_hair_is_refused_with_a_reason() -> void:
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(
		&"headwear", &"hat_dino"
	)
	var built := _composer().build(look)
	assert_object(built.plan).is_null()
	assert_array(_codes(built.checked)).is_equal([CODE.BLOCKED])
	var problem := built.checked.problems[0]
	assert_str(problem.part_id).is_equal("hair_tuft_1")
	assert_str(problem.other_id).is_equal("hat_dino")
	assert_str(built.checked.first_message()).contains("Dino hood").contains("covers all hair")


func test_tall_hair_blocks_a_beanie_but_short_hair_does_not() -> void:
	var composer := _composer()
	var tall := HllLook.default_look().with_part(&"hair", &"hair_tuft_3").with_part(
		&"headwear", &"hat_beanie"
	)
	var short := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(
		&"headwear", &"hat_beanie"
	)
	assert_bool(composer.check(tall).ok()).is_false()
	assert_str(composer.check(tall).first_message()).contains("squashes tall hair")
	assert_bool(composer.check(short).ok()).is_true()


func test_a_part_that_needs_another_is_refused_without_it() -> void:
	var look := HllLook.default_look().with_part(&"headwear", &"hat_bow")
	var checked := _composer().check(look)
	assert_array(_codes(checked)).is_equal([CODE.MISSING_REQUIREMENT])
	assert_str(checked.first_message()).is_equal("The bow needs hair to clip onto.")
	assert_bool(_composer().check(look.with_part(&"hair", &"hair_tuft_2")).ok()).is_true()


func test_a_body_that_does_not_fit_the_outfit_is_refused_from_either_side() -> void:
	var look := HllLook.default_look().with_part(&"body", &"body_chunky").with_part(
		&"outfit", &"outfit_pajamas"
	)
	var checked := _composer().check(look)
	assert_array(_codes(checked)).is_equal([CODE.BLOCKED])
	assert_str(checked.first_message()).contains("slim body")
	assert_str(checked.problems[0].part_id).is_equal("body_chunky")


func test_unknown_wrong_and_missing_parts_each_have_their_own_code() -> void:
	var composer := _composer()
	var unknown := composer.check(HllLook.default_look().with_part(&"hair", &"hair_gone"))
	assert_array(_codes(unknown)).is_equal([CODE.UNKNOWN_PART])
	assert_str(unknown.first_message()).contains("hair_gone")
	var wrong := composer.check(HllLook.default_look().with_part(&"hair", &"hat_bow"))
	assert_bool(wrong.has_code(CODE.WRONG_SLOT)).is_true()
	var missing := composer.check(HllLook.new())
	assert_int(_codes(missing).count(CODE.MISSING_SLOT)).is_equal(HllPart.REQUIRED_SLOTS.size())
	var odd_slot := HllLook.default_look()
	odd_slot.parts[&"tail"] = &"tail_long"
	assert_bool(composer.check(odd_slot).has_code(CODE.UNKNOWN_SLOT)).is_true()
	var bad_color := HllLook.default_look()
	bad_color.colors[&"skin"] = 40
	assert_bool(composer.check(bad_color).has_code(CODE.BAD_COLOR)).is_true()
	assert_bool(composer.check(null).ok()).is_false()


func test_a_refused_build_leaves_the_composer_ready_for_the_next_look() -> void:
	var composer := _composer()
	var bad := HllLook.default_look().with_part(&"headwear", &"hat_bow")
	assert_object(composer.build(bad).plan).is_null()
	assert_object(composer.build(HllLook.default_look()).plan).is_not_null()
	assert_object(composer.build(bad).plan).is_null()
