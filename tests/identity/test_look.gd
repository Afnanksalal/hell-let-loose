extends GdUnitTestSuite
## HllLook: the ids-only description of a character, its wire form and the old
## onesie-and-skin form it replaces.


func _wire(parts: Dictionary = {}, colors: Dictionary = {}) -> Dictionary:
	var merged_colors := {"skin": 0, "clothing": 0, "hair": 0}
	merged_colors.merge(colors, true)
	return {"v": 1, "parts": parts, "colors": merged_colors}


func test_the_default_look_has_the_three_required_parts() -> void:
	var look := HllLook.default_look()
	assert_array(look.parts.keys()).contains_exactly_in_any_order([&"body", &"face", &"outfit"])
	assert_str(look.part_id(&"body")).is_equal("body_baby")
	assert_str(look.part_id(&"hair")).is_empty()
	for role in HllLookColors.ROLES:
		assert_int(look.colors[role]).is_equal(0)


func test_a_look_survives_the_wire_and_is_equal_to_itself() -> void:
	var look := (
		HllLook
		. default_look()
		. with_part(&"headwear", &"hat_dino")
		. with_color(&"skin", 3)
		. with_color(&"hair", 4)
	)
	var back := HllLook.parse(look.to_wire())
	assert_bool(back.ok()).is_true()
	assert_bool(back.look.equals(look)).is_true()
	assert_str(back.look.signature()).is_equal(look.signature())


func test_a_look_survives_json_where_numbers_come_back_as_floats() -> void:
	var look := HllLook.default_look().with_color(&"clothing", 7)
	var round_trip: Variant = JSON.parse_string(JSON.stringify(look.to_wire()))
	var back := HllLook.parse(round_trip)
	assert_bool(back.ok()).is_true()
	assert_int(back.look.colors[&"clothing"]).is_equal(7)
	assert_bool(typeof(back.look.colors[&"clothing"]) == TYPE_INT).is_true()


func test_changing_a_copy_never_changes_the_original() -> void:
	var look := HllLook.default_look()
	var other := look.with_part(&"outfit", &"outfit_pajamas").with_color(&"skin", 2)
	assert_str(look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_int(look.colors[&"skin"]).is_equal(0)
	assert_bool(look.equals(other)).is_false()
	assert_str(other.with_part(&"outfit", &"").signature()).is_not_equal(other.signature())
	var copy := other.copy()
	copy.parts[&"body"] = &"x"
	assert_str(other.part_id(&"body")).is_equal("body_baby")


func test_signatures_differ_for_different_looks_only() -> void:
	var seen: Dictionary = {}
	var rng := HllTestRng.new(11)
	var composer := HllIdentityFixture.shipped()
	for i in 200:
		var look := HllIdentityFixture.wild_look(rng, composer)
		var key := look.signature()
		var other: HllLook = seen.get(key)
		if other != null:
			assert_str(JSON.stringify(other.to_wire())).is_equal(JSON.stringify(look.to_wire()))
		seen[key] = look


func test_parse_refuses_the_wrong_shape_with_a_reason() -> void:
	var cases: Dictionary = {
		"not a dictionary": 5,
		"null": null,
		"empty": {},
		"no parts": {"v": 1, "colors": {"skin": 0, "clothing": 0, "hair": 0}},
		"no colors": {"v": 1, "parts": {}},
		"wrong version": {"v": 2, "parts": {}, "colors": {"skin": 0, "clothing": 0, "hair": 0}},
		"extra field":
		{"v": 1, "parts": {}, "colors": {"skin": 0, "clothing": 0, "hair": 0}, "x": 1},
		"parts is a list": _wire().merged({"parts": []}, true),
		"bad part id": _wire({"body": "Bad Id"}),
		"part id not text": _wire({"body": 5}),
		"unknown slot": _wire({"tail": "tail_long"}),
		"too many parts":
		_wire(
			{
				"a": "x",
				"b": "x",
				"c": "x",
				"d": "x",
				"e": "x",
				"f": "x",
				"g": "x",
				"h": "x",
				"i": "x"
			}
		),
		"colour is text": _wire({}, {"skin": "red"}),
		"colour is fractional": _wire({}, {"skin": 1.5}),
		"colour negative": _wire({}, {"skin": -1}),
		"colour past the palette": _wire({}, {"skin": HllLookColors.count(&"skin")}),
		"colour far past": _wire({}, {"hair": 99}),
		"missing role": {"v": 1, "parts": {}, "colors": {"skin": 0}},
	}
	for label: String in cases:
		var parsed := HllLook.parse(cases[label])
		assert_bool(parsed.ok()).override_failure_message("%s was accepted" % label).is_false()
		assert_str(parsed.error).override_failure_message("%s has no reason" % label).is_not_empty()


func test_parse_takes_the_largest_colour_of_each_palette() -> void:
	var colors := {
		"skin": HllLookColors.count(&"skin") - 1,
		"clothing": HllLookColors.count(&"clothing") - 1,
		"hair": HllLookColors.count(&"hair") - 1,
	}
	assert_bool(HllLook.parse(_wire({}, colors)).ok()).is_true()


func test_damaged_data_never_crashes_parse_or_restore() -> void:
	var rng := HllTestRng.new(HllFuzz.env_seed(5))
	var good := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").to_wire()
	for i in HllFuzz.env_iterations(300):
		var damaged: Variant = HllFuzz.mutate_variant(rng, good, 0.3)
		var parsed := HllLook.parse(damaged)
		if parsed.ok():
			assert_str(parsed.error).is_empty()
		else:
			assert_str(parsed.error).is_not_empty()
		var restored := HllLook.restore(damaged)
		if restored != null:
			for role in HllLookColors.ROLES:
				assert_int(restored.colors[role]).is_between(0, HllLookColors.count(role) - 1)
		var random: Variant = HllFuzz.random_variant(rng)
		assert_bool(HllLook.parse(random).ok()).is_false()


# --- restore (saved data) -----------------------------------------------------------


func test_restore_keeps_what_it_can_from_a_save_of_another_build() -> void:
	var raw := _wire({"body": "body_baby", "tail": "tail_long", "hair": "hair_new"}, {"skin": 15})
	var restored := HllLook.restore(raw)
	assert_object(restored).is_not_null()
	assert_bool(restored.parts.has(&"tail")).is_false()
	assert_str(restored.part_id(&"hair")).is_equal("hair_new")
	assert_int(restored.colors[&"skin"]).is_equal(15 % HllLookColors.count(&"skin"))


func test_restore_refuses_the_wrong_shape() -> void:
	assert_object(HllLook.restore(5)).is_null()
	assert_object(HllLook.restore({"v": 1})).is_null()
	assert_object(HllLook.restore(_wire({"body": 7}))).is_null()


# --- the old onesie and skin form ---------------------------------------------------


func test_the_old_form_becomes_default_parts_in_those_colours() -> void:
	var look := HllLook.from_legacy(5, 2)
	assert_str(look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_int(look.colors[&"clothing"]).is_equal(5)
	assert_int(look.colors[&"skin"]).is_equal(2)
	assert_int(look.legacy_indices()["onesie"]).is_equal(5)
	assert_int(look.legacy_indices()["skin"]).is_equal(2)


func test_old_indices_wrap_as_they_always_did_and_hostile_ones_become_zero() -> void:
	assert_int(HllLook.from_legacy(11, 6).colors[&"clothing"]).is_equal(
		11 % HllLookColors.count(&"clothing")
	)
	assert_int(HllLook.from_legacy(11, 6).colors[&"skin"]).is_equal(
		6 % HllLookColors.count(&"skin")
	)
	assert_int(HllLook.from_legacy(5.0, 2.0).colors[&"clothing"]).is_equal(5)
	for hostile: Variant in [-1, 16, 99, "red", 2.5, null, NAN, INF, [], {}, true]:
		var look := HllLook.from_legacy(hostile, hostile)
		assert_int(look.colors[&"clothing"]).is_equal(0)
		assert_int(look.colors[&"skin"]).is_equal(0)


func test_only_a_dictionary_without_the_new_fields_is_the_old_form() -> void:
	assert_bool(HllLook.is_legacy({"onesie": 1, "skin": 2})).is_true()
	assert_bool(HllLook.is_legacy({})).is_true()
	assert_bool(HllLook.is_legacy({"parts": {}})).is_false()
	assert_bool(HllLook.is_legacy({"v": 1})).is_false()
	assert_bool(HllLook.is_legacy({"colors": {}})).is_false()
	assert_bool(HllLook.is_legacy(5)).is_false()
	assert_bool(HllLook.is_legacy(null)).is_false()


func test_colours_wrap_instead_of_failing_when_a_palette_shrinks() -> void:
	var size := HllLookColors.count(&"skin")
	assert_that(HllLookColors.color(&"skin", size)).is_equal(HllLookColors.color(&"skin", 0))
	assert_that(HllLookColors.color(&"skin", -1)).is_equal(HllLookColors.color(&"skin", size - 1))
	assert_that(HllLookColors.color(&"nothing", 0)).is_equal(Color.WHITE)
	assert_int(HllLookColors.count(&"nothing")).is_equal(0)
	assert_that(HllLookColors.tint_color(&"none", {})).is_equal(Color.WHITE)
	assert_that(HllLookColors.tint_color(&"hair", {&"hair": 1})).is_equal(HllLookColors.HAIR[1])
