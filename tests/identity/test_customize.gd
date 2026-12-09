extends GdUnitTestSuite
## The customization screen: preview, choices, reasons for unavailable ones, saving, and
## keyboard and controller focus.

const SCENE := preload("res://game/scenes/customize/customize.tscn")
const PATH: String = "user://test_customize_player.json"


## These tests check the layered fallback art, which draws when no rig ships.
func before_test() -> void:
	HllCharacterView.default_rig_root = "res://tests/fixtures/no_rigs"


func after_test() -> void:
	HllCharacterView.default_rig_root = HllRigLibrary.CHAR_DIR
	HllSaveStore.delete(PATH)


func _screen(look: HllLook = null) -> HllCustomize:
	var player := HllPlayerData.new()
	player.display_name = "Tester"
	if look != null:
		player.look = look
	var screen: HllCustomize = SCENE.instantiate()
	screen.composer = HllIdentityFixture.shipped()
	screen.composer.warn = func(_message: String) -> void: pass
	screen.player = player
	screen.player_path = PATH
	add_child(auto_free(screen))
	return screen


func _all_controls(screen: HllCustomize) -> Array[Control]:
	var out: Array[Control] = []
	for row in screen.focus_rows():
		for control: Control in row:
			out.append(control)
	return out


# --- opening and the preview --------------------------------------------------------


func test_it_opens_on_the_saved_character_and_shows_it() -> void:
	var look := HllLook.default_look().with_part(&"hair", &"hair_tuft_2").with_color(&"skin", 2)
	var screen := _screen(look)
	assert_bool(screen.look.equals(look)).is_true()
	var expected := HllIdentityFixture.shipped().build(look).plan
	assert_array(screen.preview().plan().art_ids()).is_equal(expected.art_ids())
	assert_int(screen.preview().layer_count()).is_equal(expected.layers.size())
	assert_bool(screen.option_button(&"hair", &"hair_tuft_2").button_pressed).is_true()
	assert_bool(screen.option_button(&"hair", &"hair_tuft_1").button_pressed).is_false()
	assert_bool(screen.swatch_button(&"skin", 2).button_pressed).is_true()
	assert_bool(screen.swatch_button(&"skin", 0).button_pressed).is_false()
	assert_bool(screen.option_button(&"hair", &"").button_pressed).is_false()
	assert_bool(screen.option_button(&"headwear", &"").button_pressed).is_true()


func test_every_part_and_every_colour_has_a_choice() -> void:
	var screen := _screen()
	var composer := HllIdentityFixture.shipped()
	for slot in HllPart.SLOTS:
		for part in composer.parts_in_slot(slot):
			assert_object(screen.option_button(slot, part.id)).is_not_null()
			assert_str(screen.option_button(slot, part.id).text).is_not_empty()
		assert_bool(screen.option_button(slot, &"") != null).is_equal(
			not HllPart.REQUIRED_SLOTS.has(slot)
		)
	for role in HllLookColors.ROLES:
		for index in HllLookColors.count(role):
			assert_object(screen.swatch_button(role, index)).is_not_null()


func test_the_preview_can_show_every_pose() -> void:
	var screen := _screen()
	for pose in [HllPose.IDLE, HllPose.MOVE, HllPose.INTERACT, HllPose.ATTACK]:
		var button := screen.pose_button(pose)
		assert_object(button).is_not_null()
		button.pressed.emit()
		assert_str(screen.preview().pose_id).is_equal(String(pose))
		assert_bool(screen.pose_button(pose).button_pressed).is_true()
	assert_bool(screen.pose_button(HllPose.IDLE).button_pressed).is_false()


# --- choosing -----------------------------------------------------------------------


func test_choosing_a_part_changes_the_character_and_the_preview() -> void:
	var screen := _screen()
	assert_str(screen.select(&"hair", &"hair_tuft_1")).is_empty()
	assert_str(screen.look.part_id(&"hair")).is_equal("hair_tuft_1")
	assert_bool(screen.preview().plan().art_ids().has(&"hair_tuft_1")).is_true()
	assert_bool(screen.option_button(&"hair", &"hair_tuft_1").button_pressed).is_true()
	assert_bool(screen.option_button(&"hair", &"").button_pressed).is_false()
	assert_str(screen.feedback()).contains("Tuft 1 chosen")


func test_pressing_a_choice_button_chooses_it() -> void:
	var screen := _screen()
	screen.option_button(&"outfit", &"outfit_pajamas").pressed.emit()
	assert_str(screen.look.part_id(&"outfit")).is_equal("outfit_pajamas")
	screen.swatch_button(&"clothing", 4).pressed.emit()
	assert_int(screen.look.colors[&"clothing"]).is_equal(4)
	assert_bool(screen.swatch_button(&"clothing", 4).button_pressed).is_true()


func test_a_choice_that_does_not_fit_is_refused_with_a_reason_and_changes_nothing() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"hair", &"hair_tuft_1"))
	var before := screen.look.signature()
	var art_before := screen.preview().plan().art_ids()
	var reason := screen.select(&"headwear", &"hat_dino")
	assert_str(reason).contains("covers all hair")
	assert_str(screen.feedback()).is_equal(reason)
	assert_str(screen.look.signature()).is_equal(before)
	assert_array(screen.preview().plan().art_ids()).is_equal(art_before)
	assert_bool(screen.option_button(&"headwear", &"hat_dino").button_pressed).is_false()
	assert_bool(screen.option_button(&"headwear", &"").button_pressed).is_true()


func test_a_refusal_does_not_stop_the_next_valid_choice() -> void:
	var screen := _screen()
	assert_str(screen.select(&"headwear", &"hat_bow")).contains("bow needs hair")
	assert_str(screen.select(&"hair", &"hair_tuft_1")).is_empty()
	assert_str(screen.select(&"headwear", &"hat_bow")).is_empty()
	assert_str(screen.look.part_id(&"headwear")).is_equal("hat_bow")


func test_pressing_an_unavailable_button_shows_its_reason_and_leaves_it_unpressed() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"body", &"body_chunky"))
	var button := screen.option_button(&"outfit", &"outfit_pajamas")
	button.pressed.emit()
	assert_str(screen.feedback()).contains("slim body")
	assert_bool(button.button_pressed).is_false()
	assert_str(screen.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_unavailable_choices_are_dimmed_and_explain_themselves_but_stay_focusable() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"hair", &"hair_tuft_1"))
	var dino := screen.option_button(&"headwear", &"hat_dino")
	assert_bool(dino.disabled).is_false()
	assert_int(dino.focus_mode).is_equal(Control.FOCUS_ALL)
	assert_float(dino.modulate.a).is_less(1.0)
	assert_str(dino.tooltip_text).contains("covers all hair")
	var bow := screen.option_button(&"headwear", &"hat_bow")
	assert_float(bow.modulate.a).is_equal(1.0)
	assert_str(bow.tooltip_text).is_empty()


func test_availability_updates_as_the_character_changes() -> void:
	var screen := _screen()
	var bow := screen.option_button(&"headwear", &"hat_bow")
	assert_float(bow.modulate.a).is_less(1.0)
	screen.select(&"hair", &"hair_tuft_1")
	assert_float(bow.modulate.a).is_equal(1.0)
	screen.select(&"headwear", &"hat_bow")
	assert_float(screen.option_button(&"hair", &"").modulate.a).is_less(1.0)
	assert_str(screen.select(&"hair", &"")).contains("bow needs hair")
	assert_str(screen.look.part_id(&"hair")).is_equal("hair_tuft_1")


func test_an_optional_part_can_be_taken_off_and_a_required_one_cannot() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"hair", &"hair_tuft_1"))
	assert_str(screen.select(&"hair", &"")).is_empty()
	assert_str(screen.look.part_id(&"hair")).is_empty()
	assert_str(screen.feedback()).contains("taken off")
	assert_str(screen.select(&"outfit", &"")).contains("needs its outfit")
	assert_str(screen.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_unknown_slots_parts_and_colours_are_refused_without_a_crash() -> void:
	var screen := _screen()
	var before := screen.look.signature()
	assert_str(screen.select(&"feet", &"boots")).is_not_empty()
	assert_str(screen.select(&"hair", &"hair_gone")).contains("hair_gone")
	assert_str(screen.select(&"hair", &"hat_bow")).is_not_empty()
	assert_str(screen.select_color(&"skin", 99)).is_not_empty()
	assert_str(screen.select_color(&"skin", -1)).is_not_empty()
	assert_str(screen.select_color(&"eyes", 0)).is_not_empty()
	assert_str(screen.look.signature()).is_equal(before)


func test_colours_change_the_picture_and_not_the_parts() -> void:
	var screen := _screen()
	var parts_before := screen.look.parts.duplicate()
	var tint_before := screen.preview().sprite_at(0).modulate
	assert_str(screen.select_color(&"skin", 3)).is_empty()
	assert_dict(screen.look.parts).is_equal(parts_before)
	assert_that(screen.preview().sprite_at(0).modulate).is_not_equal(tint_before)
	assert_that(screen.preview().sprite_at(0).modulate).is_equal(Palette.SKIN[3])


func test_surprise_me_gives_an_allowed_look_and_repeats_for_a_seed() -> void:
	var a := _screen()
	var b := _screen()
	a.rng.seed = 12
	b.rng.seed = 12
	for i in 20:
		a.surprise()
		b.surprise()
		assert_bool(HllIdentityFixture.shipped().check(a.look).ok()).is_true()
		assert_str(a.look.signature()).is_equal(b.look.signature())
		assert_array(a.preview().plan().art_ids()).is_equal(
			HllIdentityFixture.shipped().build(a.look).plan.art_ids()
		)


func test_reset_puts_back_what_the_screen_opened_with() -> void:
	var screen := _screen()
	var opened := screen.look.signature()
	screen.select(&"outfit", &"outfit_pajamas")
	screen.select_color(&"hair", 3)
	screen.reset()
	assert_str(screen.look.signature()).is_equal(opened)
	assert_bool(screen.option_button(&"outfit", &"outfit_onesie").button_pressed).is_true()
	assert_str(screen.feedback()).contains("saved character")


func test_property_no_sequence_of_choices_ever_leaves_a_look_that_is_not_allowed() -> void:
	var screen := _screen()
	var composer := HllIdentityFixture.shipped()
	var seed_value := HllFuzz.env_seed(515)
	var rng := HllTestRng.new(seed_value)
	var refused := 0
	for i in HllFuzz.env_iterations(300):
		var slot: StringName = rng.pick(HllPart.SLOTS)
		var choices: Array[StringName] = [&""]
		for part in composer.parts_in_slot(slot):
			choices.append(part.id)
		if rng.chance(0.05):
			choices.append(&"part_that_is_gone")
		var reason := screen.select(slot, rng.pick(choices))
		if not reason.is_empty():
			refused += 1
			assert_str(screen.feedback()).is_equal(reason)
		(
			assert_bool(composer.check(screen.look).ok())
			. override_failure_message(
				"seed %d iteration %d: %s" % [seed_value, i, screen.look.signature()]
			)
			. is_true()
		)
	assert_int(refused).is_greater(10)
