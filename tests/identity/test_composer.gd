extends GdUnitTestSuite
## HllComposer: strict builds, refusals with reasons, graceful repair and the picker's
## answers, on the shipped parts and on small content made in code.

const Code := HllComposer.Code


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
			HllLook.default_look().with_part(&"body", &"body_chunky").with_part(&"hair", &"hair_tuft_1")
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
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(&"headwear", &"hat_dino")
	var built := _composer().build(look)
	assert_object(built.plan).is_null()
	assert_array(_codes(built.checked)).is_equal([Code.BLOCKED])
	var problem := built.checked.problems[0]
	assert_str(problem.part_id).is_equal("hair_tuft_1")
	assert_str(problem.other_id).is_equal("hat_dino")
	assert_str(built.checked.first_message()).contains("Dino hood").contains("covers all hair")


func test_tall_hair_blocks_a_beanie_but_short_hair_does_not() -> void:
	var composer := _composer()
	var tall := HllLook.default_look().with_part(&"hair", &"hair_tuft_3").with_part(&"headwear", &"hat_beanie")
	var short := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(&"headwear", &"hat_beanie")
	assert_bool(composer.check(tall).ok()).is_false()
	assert_str(composer.check(tall).first_message()).contains("squashes tall hair")
	assert_bool(composer.check(short).ok()).is_true()


func test_a_part_that_needs_another_is_refused_without_it() -> void:
	var look := HllLook.default_look().with_part(&"headwear", &"hat_bow")
	var checked := _composer().check(look)
	assert_array(_codes(checked)).is_equal([Code.MISSING_REQUIREMENT])
	assert_str(checked.first_message()).is_equal("The bow needs hair to clip onto.")
	assert_bool(_composer().check(look.with_part(&"hair", &"hair_tuft_2")).ok()).is_true()


func test_a_body_that_does_not_fit_the_outfit_is_refused_from_either_side() -> void:
	var look := HllLook.default_look().with_part(&"body", &"body_chunky").with_part(&"outfit", &"outfit_pajamas")
	var checked := _composer().check(look)
	assert_array(_codes(checked)).is_equal([Code.BLOCKED])
	assert_str(checked.first_message()).contains("slim body")
	assert_str(checked.problems[0].part_id).is_equal("body_chunky")


func test_unknown_wrong_and_missing_parts_each_have_their_own_code() -> void:
	var composer := _composer()
	var unknown := composer.check(HllLook.default_look().with_part(&"hair", &"hair_gone"))
	assert_array(_codes(unknown)).is_equal([Code.UNKNOWN_PART])
	assert_str(unknown.first_message()).contains("hair_gone")
	var wrong := composer.check(HllLook.default_look().with_part(&"hair", &"hat_bow"))
	assert_bool(wrong.has_code(Code.WRONG_SLOT)).is_true()
	var missing := composer.check(HllLook.new())
	assert_int(_codes(missing).count(Code.MISSING_SLOT)).is_equal(HllPart.REQUIRED_SLOTS.size())
	var odd_slot := HllLook.default_look()
	odd_slot.parts[&"tail"] = &"tail_long"
	assert_bool(composer.check(odd_slot).has_code(Code.UNKNOWN_SLOT)).is_true()
	var bad_color := HllLook.default_look()
	bad_color.colors[&"skin"] = 40
	assert_bool(composer.check(bad_color).has_code(Code.BAD_COLOR)).is_true()
	assert_bool(composer.check(null).ok()).is_false()


func test_a_refused_build_leaves_the_composer_ready_for_the_next_look() -> void:
	var composer := _composer()
	var bad := HllLook.default_look().with_part(&"headwear", &"hat_bow")
	assert_object(composer.build(bad).plan).is_null()
	assert_object(composer.build(HllLook.default_look()).plan).is_not_null()
	assert_object(composer.build(bad).plan).is_null()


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
	var look := HllLook.default_look().with_part(&"outfit", &"outfit_removed").with_part(&"face", &"face_gone")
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
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(&"headwear", &"hat_dino")
	var built := composer.build_safe(look)
	assert_bool(composer.check(built.plan.look).ok()).is_true()
	assert_str(built.plan.look.part_id(&"body")).is_equal("body_baby")
	assert_int(built.plan.look.parts.size()).is_equal(look.parts.size() - 1)


func test_an_outfit_that_does_not_fit_the_body_is_replaced_and_the_body_kept() -> void:
	var composer := _composer()
	_quiet(composer)
	var look := HllLook.default_look().with_part(&"body", &"body_chunky").with_part(&"outfit", &"outfit_pajamas")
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
	var composer := HllIdentityFixture.composer_of(
		[
			HllIdentityFixture.part(&"body_other", HllPart.SLOT_BODY),
			HllIdentityFixture.part(&"face_other", HllPart.SLOT_FACE),
			HllIdentityFixture.part(&"outfit_other", HllPart.SLOT_OUTFIT),
		]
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


# --- the picker ---------------------------------------------------------------------


func test_options_list_every_part_of_a_slot_and_mark_the_selected_one() -> void:
	var composer := _composer()
	var options := composer.options(HllLook.default_look(), HllPart.SLOT_FACE)
	assert_int(options.size()).is_equal(composer.parts_in_slot(HllPart.SLOT_FACE).size())
	var selected: Array[StringName] = []
	for option in options:
		assert_object(option.part).is_not_null()
		if option.selected:
			selected.append(option.part.id)
	assert_array(selected).is_equal([&"face_happy"])


func test_an_optional_slot_starts_with_a_none_choice() -> void:
	var options := _composer().options(HllLook.default_look(), HllPart.SLOT_HAIR)
	assert_object(options[0].part).is_null()
	assert_bool(options[0].selected).is_true()
	assert_bool(options[0].available).is_true()


func test_unavailable_choices_say_why_and_available_ones_say_nothing() -> void:
	var composer := _composer()
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1")
	for option in composer.options(look, HllPart.SLOT_HEADWEAR):
		if option.part == null:
			continue
		if option.part.id == &"hat_dino":
			assert_bool(option.available).is_false()
			assert_str(option.reason).contains("covers all hair")
		else:
			assert_bool(option.available).is_true()
			assert_str(option.reason).is_empty()


func test_taking_hair_off_is_unavailable_while_the_bow_needs_it() -> void:
	var composer := _composer()
	var look := (
		HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(&"headwear", &"hat_bow")
	)
	var none := composer.options(look, HllPart.SLOT_HAIR)[0]
	assert_bool(none.available).is_false()
	assert_str(none.reason).contains("bow needs hair")


func test_the_pajamas_are_unavailable_on_the_wide_body_and_the_wide_body_when_in_pajamas() -> void:
	var composer := _composer()
	var wide := HllLook.default_look().with_part(&"body", &"body_chunky")
	for option in composer.options(wide, HllPart.SLOT_OUTFIT):
		assert_bool(option.available).is_equal(option.part.id != &"outfit_pajamas")
	var pajamas := HllLook.default_look().with_part(&"outfit", &"outfit_pajamas")
	for option in composer.options(pajamas, HllPart.SLOT_BODY):
		assert_bool(option.available).is_equal(option.part.id != &"body_chunky")


func test_check_equip_names_only_what_the_new_part_breaks() -> void:
	var composer := _composer()
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1")
	assert_bool(composer.check_equip(look, &"headwear", &"hat_bow").ok()).is_true()
	assert_bool(composer.check_equip(look, &"headwear", &"hat_dino").ok()).is_false()
	assert_bool(composer.check_equip(look, &"headwear", &"hat_missing").ok()).is_false()
	assert_bool(composer.check_equip(look, &"hair", &"hat_bow").ok()).is_false()
	var broken := HllLook.default_look().with_part(&"face", &"face_missing")
	assert_bool(composer.check_equip(broken, &"headwear", &"hat_beanie").ok()).is_true()


func test_parts_in_a_slot_follow_their_sort_order() -> void:
	var ids: Array[StringName] = []
	for part in _composer().parts_in_slot(HllPart.SLOT_BODY):
		ids.append(part.id)
	assert_array(ids).is_equal([&"body_baby", &"body_chunky"])


# --- properties over many seeded looks ----------------------------------------------


func test_property_strict_and_safe_builds_agree_with_check() -> void:
	var composer := _composer()
	_quiet(composer)
	var seed_value := HllFuzz.env_seed(2024)
	var rng := HllTestRng.new(seed_value)
	var allowed := 0
	var refused := 0
	for i in HllFuzz.env_iterations(400):
		var look := HllIdentityFixture.wild_look(rng, composer)
		var where := "seed %d iteration %d (%s)" % [seed_value, i, look.signature()]
		var checked := composer.check(look)
		var strict := composer.build(look)
		var safe := composer.build_safe(look)
		assert_bool(strict.plan != null).override_failure_message(where).is_equal(checked.ok())
		assert_object(safe.plan).override_failure_message(where).is_not_null()
		assert_bool(composer.check(safe.plan.look).ok()).override_failure_message(where).is_true()
		assert_bool(safe.repairs.is_empty()).override_failure_message(where).is_equal(checked.ok())
		assert_bool(safe.plan.layers.is_empty()).override_failure_message(where).is_false()
		if checked.ok():
			allowed += 1
			assert_str(safe.plan.look.signature()).override_failure_message(where).is_equal(
				look.signature()
			)
		else:
			refused += 1
	assert_int(allowed).is_greater(20)
	assert_int(refused).is_greater(20)


func test_property_options_match_check_equip_and_random_looks_are_allowed() -> void:
	var composer := _composer()
	var seed_value := HllFuzz.env_seed(77)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var picker := HllTestRng.new(seed_value)
	var seen: Dictionary = {}
	for i in HllFuzz.env_iterations(150):
		var look := composer.random_look(rng)
		var where := "seed %d iteration %d" % [seed_value, i]
		assert_bool(composer.check(look).ok()).override_failure_message(where).is_true()
		seen[look.signature()] = true
		var slot: StringName = picker.pick(HllPart.SLOTS)
		for option in composer.options(look, slot):
			if option.part == null:
				continue
			var verdict := composer.check_equip(look, slot, option.part.id).ok()
			assert_bool(option.available).override_failure_message(where).is_equal(verdict)
			if option.available:
				assert_bool(composer.check(look.with_part(slot, option.part.id)).ok()).override_failure_message(
					where
				).is_true()
	assert_int(seen.size()).is_greater(60)


func test_random_looks_repeat_for_the_same_seed() -> void:
	var composer := _composer()
	for seed_value in [1, 2, 3]:
		var a := RandomNumberGenerator.new()
		a.seed = seed_value
		var b := RandomNumberGenerator.new()
		b.seed = seed_value
		for i in 10:
			assert_str(composer.random_look(a).signature()).is_equal(composer.random_look(b).signature())


func test_every_allowed_look_has_a_stable_distinct_picture() -> void:
	# Two looks that differ in any part or colour draw differently, so players can be
	# told apart by how they look.
	var composer := _composer()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var pictures: Dictionary = {}
	for i in 120:
		var look := composer.random_look(rng)
		var picture := _picture(composer.build(look).plan)
		var other: HllLook = pictures.get(picture)
		if other != null and not other.equals(look):
			# The only choice that draws nothing is the hair colour of a character with no hair.
			assert_bool(other.parts.has(&"hair") or look.parts.has(&"hair")).override_failure_message(
				"%s and %s draw the same" % [other.signature(), look.signature()]
			).is_false()
		pictures[picture] = look


func _picture(plan: HllCharacterPlan) -> String:
	var bits: PackedStringArray = []
	for layer in plan.layers:
		bits.append("%s@%s*%s#%s" % [layer.art, layer.position, layer.scale, layer.tint.to_html()])
	return "|".join(bits)
