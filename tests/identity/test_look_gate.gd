extends GdUnitTestSuite
## The host's check of a presented look: only ids the registry has, only parts that fit,
## and the old onesie-and-skin form still read.


func _gate() -> HllLookGate:
	return HllLookGate.new(HllIdentityFixture.shipped())


func _wire(parts: Dictionary) -> Dictionary:
	var look := HllLook.new()
	look.parts[&"body"] = &"body_baby"
	look.parts[&"face"] = &"face_happy"
	look.parts[&"outfit"] = &"outfit_onesie"
	for slot: StringName in parts:
		look.parts[slot] = StringName(parts[slot])
	return look.to_wire()


func test_a_valid_look_is_admitted_unchanged() -> void:
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_2").with_color(&"hair", 4)
	var admission := _gate().admit(look.to_wire())
	assert_bool(admission.ok()).is_true()
	assert_bool(admission.legacy).is_false()
	assert_str(admission.reason).is_empty()
	assert_bool(admission.look.equals(look)).is_true()


func test_an_id_the_host_does_not_have_is_refused_and_named() -> void:
	var admission := _gate().admit(_wire({"hair": "hair_from_a_mod"}))
	assert_bool(admission.ok()).is_false()
	assert_str(admission.reason).contains("hair_from_a_mod")
	assert_object(admission.look).is_null()


func test_parts_that_do_not_fit_together_are_refused_with_the_reason() -> void:
	var tall := _gate().admit(_wire({"hair": "hair_tuft_3", "headwear": "hat_beanie"}))
	assert_bool(tall.ok()).is_false()
	assert_str(tall.reason).contains("squashes tall hair")
	var lonely_bow := _gate().admit(_wire({"headwear": "hat_bow"}))
	assert_str(lonely_bow.reason).contains("bow needs hair")
	var wide := _gate().admit(_wire({"body": "body_chunky", "outfit": "outfit_pajamas"}))
	assert_bool(wide.ok()).is_false()


func test_a_part_in_the_wrong_slot_and_a_missing_required_slot_are_refused() -> void:
	assert_bool(_gate().admit(_wire({"hair": "hat_bow"})).ok()).is_false()
	var no_outfit := HllLook.default_look()
	no_outfit.parts.erase(&"outfit")
	assert_bool(_gate().admit(no_outfit.to_wire()).ok()).is_false()


func test_a_look_of_the_wrong_shape_is_refused_before_the_registry_is_asked() -> void:
	for raw: Variant in [null, 5, "look", [], true, Vector2.ONE]:
		var admission := _gate().admit(raw)
		assert_bool(admission.ok()).override_failure_message(str(raw)).is_false()
		assert_str(admission.reason).is_not_empty()
	var bad_shapes: Array[Dictionary] = [
		{"v": 1, "parts": {"body": 7}, "colors": {"skin": 0, "clothing": 0, "hair": 0}},
		{"v": 1, "parts": {"tail": "tail_long"}, "colors": {"skin": 0, "clothing": 0, "hair": 0}},
		{"v": 1, "parts": {}, "colors": {"skin": 99, "clothing": 0, "hair": 0}},
		{"v": 3, "parts": {}, "colors": {"skin": 0, "clothing": 0, "hair": 0}},
		{"parts": {}},
		{"colors": {"skin": 0, "clothing": 0, "hair": 0}},
		{
			"v": 1,
			"parts": {"body": "x".repeat(200)},
			"colors": {"skin": 0, "clothing": 0, "hair": 0}
		},
	]
	for raw in bad_shapes:
		assert_bool(_gate().admit(raw).ok()).override_failure_message(str(raw)).is_false()


func test_the_old_form_is_read_as_default_parts_in_those_colours() -> void:
	var admission := _gate().admit({"onesie": 5, "skin": 2})
	assert_bool(admission.ok()).is_true()
	assert_bool(admission.legacy).is_true()
	assert_int(admission.look.colors[&"clothing"]).is_equal(5)
	assert_int(admission.look.colors[&"skin"]).is_equal(2)
	assert_str(admission.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_hostile_old_form_values_become_the_first_colours_and_still_join() -> void:
	for raw: Dictionary in [
		{"onesie": 99, "skin": -1},
		{"onesie": "red", "skin": 2.5},
		{},
		{"onesie": null},
		{"onesie": NAN, "skin": INF},
		{"unrelated": 1},
	]:
		var admission := _gate().admit(raw)
		assert_bool(admission.ok()).override_failure_message(str(raw)).is_true()
		assert_int(admission.look.colors[&"clothing"]).is_equal(0)
		assert_int(admission.look.colors[&"skin"]).is_equal(0)


func test_a_host_that_lacks_the_default_parts_admits_nothing_it_cannot_draw() -> void:
	var bare := HllLookGate.new(HllIdentityFixture.composer_of([]))
	assert_bool(bare.admit(HllLook.default_look().to_wire()).ok()).is_false()
	assert_bool(bare.admit({"onesie": 1, "skin": 1}).ok()).is_false()


func test_property_whatever_is_admitted_is_allowed_and_whatever_is_refused_has_a_reason() -> void:
	var gate := _gate()
	var composer := HllIdentityFixture.shipped()
	var rng := HllTestRng.new(HllFuzz.env_seed(404))
	var good := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").to_wire()
	var admitted := 0
	for i in HllFuzz.env_iterations(500):
		var raw: Variant
		match i % 3:
			0:
				raw = HllFuzz.mutate_variant(rng, good, 0.25)
			1:
				raw = HllFuzz.random_variant(rng)
			_:
				raw = HllIdentityFixture.wild_look(rng, composer).to_wire()
		var admission := gate.admit(raw)
		var where := "seed %d iteration %d: %s" % [rng.seed_value, i, str(raw)]
		if admission.ok():
			admitted += 1
			assert_str(admission.reason).override_failure_message(where).is_empty()
			(
				assert_bool(composer.check(admission.look).ok())
				. override_failure_message(where)
				. is_true()
			)
		else:
			assert_str(admission.reason).override_failure_message(where).is_not_empty()
			assert_object(admission.look).is_null()
	assert_int(admitted).is_greater(20)
