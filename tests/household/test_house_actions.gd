extends GdUnitTestSuite
## What pressing "interact" at a thing asks of the household, by time of day and by what
## the baby holds.


func _plan(kind: StringName, phase: Phase.Id, view: Dictionary = {}) -> Dictionary:
	return HllHouseActions.plan(kind, phase, view, "E  default")


func _verbs(plan: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for step: Dictionary in plan["steps"]:
		out.append(String(step["verb"]))
	return out


func test_by_day_the_flashlight_is_taken_unless_it_is_already_held() -> void:
	assert_array(_verbs(_plan(&"flashlight", Phase.Id.DAY))).is_equal(["take"])
	var held := _plan(&"flashlight", Phase.Id.DAY, {"held": ["flashlight"]})
	assert_array(held["steps"]).is_empty()
	assert_str(held["line"]).contains("already")


func test_the_cookie_jar_gives_then_eats() -> void:
	assert_array(_verbs(_plan(&"cookie_jar", Phase.Id.DAY))).is_equal(["take"])
	assert_array(_verbs(_plan(&"cookie_jar", Phase.Id.DAY, {"held": ["cookie"]}))).is_equal(["eat"])


func test_the_dog_is_fed_petted_or_stares() -> void:
	assert_array(_verbs(_plan(&"dog", Phase.Id.DAY, {"held": ["cookie"]}))).is_equal(["feed_dog"])
	assert_array(_verbs(_plan(&"dog", Phase.Id.DAY, {"dog_friend": true}))).is_equal(["pet_dog"])
	assert_str(_plan(&"dog", Phase.Id.DAY)["line"]).contains("empty hands")


func test_a_broken_vase_only_gets_a_line() -> void:
	assert_bool(_plan(&"vase", Phase.Id.DAY)["slow_motion"]).is_true()
	var gone := _plan(&"vase", Phase.Id.DAY, {"vase_gone": true})
	assert_array(gone["steps"]).is_empty()
	assert_str(gone["line"]).is_not_empty()


func test_the_crib_naps_by_day_and_ends_it() -> void:
	var plan := _plan(&"crib", Phase.Id.DAY)
	assert_array(_verbs(plan)).is_equal(["nap"])
	assert_bool(plan["ends_day"]).is_true()


func test_at_sunset_the_chest_hides_and_unhides() -> void:
	assert_array(_verbs(_plan(&"toy_chest", Phase.Id.SUNSET))).is_equal(["hide"])
	var hiding := _plan(&"toy_chest", Phase.Id.SUNSET, {"stage": HllEscape.Stage.HIDING})
	assert_array(_verbs(hiding)).is_equal(["unhide"])


func test_a_toy_is_taken_before_it_is_thrown() -> void:
	assert_array(_verbs(_plan(&"toy_pile", Phase.Id.SUNSET))).is_equal(["take", "distract"])
	assert_array(_verbs(_plan(&"toy_pile", Phase.Id.SUNSET, {"held": ["toy"]}))).is_equal(
		["distract"]
	)


func test_a_held_blanket_can_be_left_in_the_crib_as_a_decoy() -> void:
	var plan := _plan(&"crib", Phase.Id.SUNSET, {"held": ["blanket"]})
	assert_array(_verbs(plan)).is_equal(["drop"])
	assert_str(plan["steps"][0]["spot"]).is_equal("crib")
	assert_bool(_plan(&"crib", Phase.Id.SUNSET)["usable"]).is_false()


func test_at_dawn_only_the_crib_does_anything() -> void:
	assert_array(_verbs(_plan(&"crib", Phase.Id.DAWN))).is_equal(["return_home"])
	for kind: StringName in [&"flashlight", &"dog", &"vase", &"toy_chest", &"unknown"]:
		assert_bool(_plan(kind, Phase.Id.DAWN)["usable"]).is_false()


func test_nothing_is_usable_at_night_or_for_unknown_things() -> void:
	assert_bool(_plan(&"crib", Phase.Id.NIGHT)["usable"]).is_false()
	assert_bool(_plan(&"wardrobe", Phase.Id.DAY)["usable"]).is_false()
