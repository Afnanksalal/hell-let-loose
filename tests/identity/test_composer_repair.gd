extends GdUnitTestSuite
## HllComposer.build_safe: content that is missing or does not fit is replaced, dropped and logged,
## and the screen keeps drawing.


func _composer() -> HllComposer:
	return HllIdentityFixture.shipped()


func _quiet(composer: HllComposer) -> Array[String]:
	var seen: Array[String] = []
	composer.warn = func(message: String) -> void: seen.append(message)
	return seen


# --- repair -------------------------------------------------------------------------


func test_a_look_that_is_fine_is_used_as_it_is_and_logs_nothing() -> void:
	var composer := _composer()
	var seen := _quiet(composer)
	var built := composer.build_safe(HllLook.default_look())
	assert_bool(built.ok()).is_true()
	assert_array(built.repairs).is_empty()
	assert_array(seen).is_empty()


func test_a_missing_part_is_replaced_by_the_default_and_logged() -> void:
	var composer := _composer()
	var seen := _quiet(composer)
	var look := HllLook.default_look().with_part(&"outfit", &"outfit_removed").with_part(
		&"face", &"face_gone"
	)
	var built := composer.build_safe(look)
	assert_object(built.plan).is_not_null()
	assert_bool(built.ok()).is_false()
	assert_str(built.plan.look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_str(built.plan.look.part_id(&"face")).is_equal("face_happy")
	assert_int(built.repairs.size()).is_equal(2)
	assert_array(seen).is_equal(built.repairs)
	assert_bool(composer.check(built.plan.look).ok()).is_true()
	assert_str(look.part_id(&"outfit")).is_equal("outfit_removed")


func test_a_missing_optional_part_is_left_off() -> void:
	var composer := _composer()
	_quiet(composer)
	var built := composer.build_safe(HllLook.default_look().with_part(&"hair", &"hair_gone"))
	assert_str(built.plan.look.part_id(&"hair")).is_empty()
	assert_bool(built.repairs[0].contains("left the hair empty")).is_true()


func test_a_missing_required_slot_is_filled_with_the_default() -> void:
	var composer := _composer()
	_quiet(composer)
	var built := composer.build_safe(HllLook.new())
	assert_bool(composer.check(built.plan.look).ok()).is_true()
	assert_int(built.repairs.size()).is_equal(HllPart.REQUIRED_SLOTS.size())


func test_parts_that_do_not_fit_are_taken_off_the_optional_side_first() -> void:
	var composer := _composer()
	_quiet(composer)
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(
		&"headwear", &"hat_dino"
	)
	var built := composer.build_safe(look)
	assert_bool(composer.check(built.plan.look).ok()).is_true()
	assert_str(built.plan.look.part_id(&"body")).is_equal("body_baby")
	assert_int(built.plan.look.parts.size()).is_equal(look.parts.size() - 1)


func test_an_outfit_that_does_not_fit_the_body_is_replaced_and_the_body_kept() -> void:
	var composer := _composer()
	_quiet(composer)
	var look := HllLook.default_look().with_part(&"body", &"body_chunky").with_part(
		&"outfit", &"outfit_pajamas"
	)
	var built := composer.build_safe(look)
	assert_str(built.plan.look.part_id(&"body")).is_equal("body_chunky")
	assert_str(built.plan.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_an_unmet_need_takes_the_needy_part_off() -> void:
	var composer := _composer()
	_quiet(composer)
	var built := composer.build_safe(HllLook.default_look().with_part(&"headwear", &"hat_bow"))
	assert_str(built.plan.look.part_id(&"headwear")).is_empty()


func test_colours_that_do_not_exist_fall_back_to_the_first() -> void:
	var composer := _composer()
	_quiet(composer)
	var look := HllLook.default_look()
	look.colors[&"skin"] = 99
	look.colors[&"hair"] = -3
	var built := composer.build_safe(look)
	assert_int(built.plan.look.colors[&"skin"]).is_equal(0)
	assert_int(built.plan.look.colors[&"hair"]).is_equal(0)
	assert_int(built.repairs.size()).is_equal(2)


func test_without_the_default_parts_another_part_of_the_slot_is_used() -> void:
	var composer := (
		HllIdentityFixture
		. composer_of(
			[
				HllIdentityFixture.part(&"body_other", HllPart.SLOT_BODY),
				HllIdentityFixture.part(&"face_other", HllPart.SLOT_FACE),
				HllIdentityFixture.part(&"outfit_other", HllPart.SLOT_OUTFIT),
			]
		)
	)
	_quiet(composer)
	var built := composer.build_safe(HllLook.default_look())
	assert_bool(composer.check(built.plan.look).ok()).is_true()
	assert_str(built.plan.look.part_id(&"body")).is_equal("body_other")


func test_with_no_content_at_all_nothing_is_drawn_and_nothing_crashes() -> void:
	var composer := HllIdentityFixture.composer_of([])
	var seen := _quiet(composer)
	var built := composer.build_safe(HllLook.default_look())
	assert_object(built.plan).is_not_null()
	assert_bool(built.plan.is_empty()).is_true()
	assert_bool(built.repairs[built.repairs.size() - 1].contains("nothing is drawn")).is_true()
	assert_bool(seen.is_empty()).is_false()
	assert_object(composer.build_safe(null).plan).is_not_null()


func test_a_repair_is_written_to_the_log_once_per_message() -> void:
	var composer := _composer()
	var look := HllLook.default_look().with_part(&"hair", &"hair_logged_once")
	composer.build_safe(look)
	var logged_before: int = HllComposer._logged.size()
	composer.build_safe(look)
	composer.build_safe(look)
	assert_int(HllComposer._logged.size()).is_equal(logged_before)
	assert_bool(logged_before > 0).is_true()
