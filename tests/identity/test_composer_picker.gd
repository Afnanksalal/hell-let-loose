extends GdUnitTestSuite
## The composer's picker answers, and properties of the composer over many seeded looks.


func _composer() -> HllComposer:
	return HllIdentityFixture.shipped()


func _quiet(composer: HllComposer) -> Array[String]:
	var seen: Array[String] = []
	composer.warn = func(message: String) -> void: seen.append(message)
	return seen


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
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_part(
		&"headwear", &"hat_bow"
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
				(
					assert_bool(composer.check(look.with_part(slot, option.part.id)).ok())
					. override_failure_message(where)
					. is_true()
				)
	assert_int(seen.size()).is_greater(60)


func test_random_looks_repeat_for_the_same_seed() -> void:
	var composer := _composer()
	for seed_value in [1, 2, 3]:
		var a := RandomNumberGenerator.new()
		a.seed = seed_value
		var b := RandomNumberGenerator.new()
		b.seed = seed_value
		for i in 10:
			assert_str(composer.random_look(a).signature()).is_equal(
				composer.random_look(b).signature()
			)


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
			(
				assert_bool(other.parts.has(&"hair") or look.parts.has(&"hair"))
				. override_failure_message(
					"%s and %s draw the same" % [other.signature(), look.signature()]
				)
				. is_false()
			)
		pictures[picture] = look


func _picture(plan: HllCharacterPlan) -> String:
	var bits: PackedStringArray = []
	for layer in plan.layers:
		bits.append("%s@%s*%s#%s" % [layer.art, layer.position, layer.scale, layer.tint.to_html()])
	return "|".join(bits)
