extends GdUnitTestSuite
## The customization screen: keyboard and controller focus, saving and content that has gone
## missing.

const SCENE := preload("res://game/scenes/customize/customize.tscn")
const PATH: String = "user://test_customize_focus_player.json"


func after_test() -> void:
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


# --- keyboard and controller focus --------------------------------------------------


func test_everything_can_take_focus_and_has_neighbours() -> void:
	var screen := _screen()
	var controls := _all_controls(screen)
	assert_int(controls.size()).is_greater(30)
	for control in controls:
		assert_int(control.focus_mode).is_equal(Control.FOCUS_ALL)
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
			(
				assert_object(control.find_valid_focus_neighbor(side))
				. override_failure_message("%s has no neighbour at side %d" % [control.name, side])
				. is_not_null()
			)


func test_focus_starts_on_the_chosen_body() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"body", &"body_chunky"))
	await get_tree().process_frame
	assert_bool(screen.option_button(&"body", &"body_chunky").has_focus()).is_true()


func test_every_control_can_be_reached_from_the_first_with_the_arrow_keys() -> void:
	var screen := _screen()
	var controls := _all_controls(screen)
	var seen: Dictionary = {}
	var queue: Array[Control] = [controls[0]]
	while not queue.is_empty():
		var at: Control = queue.pop_back()
		if seen.has(at):
			continue
		seen[at] = true
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
			var next := at.find_valid_focus_neighbor(side)
			if next != null:
				queue.append(next)
	assert_int(seen.size()).is_equal(controls.size())


func test_left_and_right_walk_along_a_row_and_up_and_down_between_rows() -> void:
	var screen := _screen()
	var rows := screen.focus_rows()
	for r in rows.size():
		var row: Array = rows[r]
		for c in row.size():
			var control: Control = row[c]
			assert_object(control.find_valid_focus_neighbor(SIDE_RIGHT)).is_same(
				row[(c + 1) % row.size()]
			)
			assert_object(control.find_valid_focus_neighbor(SIDE_LEFT)).is_same(
				row[posmod(c - 1, row.size())]
			)
			var below: Array = rows[(r + 1) % rows.size()]
			assert_object(control.find_valid_focus_neighbor(SIDE_BOTTOM)).is_same(
				below[mini(c, below.size() - 1)]
			)
			var above: Array = rows[posmod(r - 1, rows.size())]
			assert_object(control.find_valid_focus_neighbor(SIDE_TOP)).is_same(
				above[mini(c, above.size() - 1)]
			)


func test_focusing_a_choice_that_does_not_fit_says_why() -> void:
	var screen := _screen(HllLook.default_look().with_part(&"hair", &"hair_tuft_1"))
	screen.option_button(&"headwear", &"hat_dino").grab_focus()
	assert_str(screen.feedback()).contains("covers all hair")
	screen.option_button(&"headwear", &"hat_beanie").grab_focus()
	assert_str(screen.feedback()).contains("covers all hair")
	assert_str(screen.look.part_id(&"headwear")).is_empty()


func test_the_cancel_key_leaves_without_saving() -> void:
	var screen := _screen()
	var left: Array[bool] = []
	screen.cancelled.connect(func() -> void: left.append(true))
	screen.select(&"outfit", &"outfit_pajamas")
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	screen._unhandled_input(event)
	assert_array(left).is_equal([true])
	assert_bool(FileAccess.file_exists(PATH)).is_false()


# --- saving -------------------------------------------------------------------------


func test_done_saves_the_look_to_the_players_file_and_reports_it() -> void:
	var screen := _screen()
	var finished: Array[HllLook] = []
	screen.finished.connect(func(look: HllLook) -> void: finished.append(look))
	screen.select(&"hair", &"hair_tuft_3")
	screen.select(&"face", &"face_determined")
	screen.select_color(&"clothing", 6)
	assert_int(screen.done()).is_equal(OK)
	assert_int(finished.size()).is_equal(1)
	assert_bool(finished[0].equals(screen.look)).is_true()
	var back := HllPlayerData.load_or_default(PATH)
	assert_bool(back.look.equals(screen.look)).is_true()
	assert_str(back.display_name).is_equal("Tester")
	assert_str(back.look.part_id(&"hair")).is_equal("hair_tuft_3")


func test_nothing_is_written_until_done() -> void:
	var screen := _screen()
	screen.select(&"outfit", &"outfit_pajamas")
	screen.cancel()
	assert_bool(FileAccess.file_exists(PATH)).is_false()
	assert_str(screen.player.look.part_id(&"outfit")).is_equal("outfit_onesie")


func test_a_failed_save_says_so_and_keeps_the_screen_open() -> void:
	var screen := _screen()
	var finished: Array[HllLook] = []
	screen.finished.connect(func(look: HllLook) -> void: finished.append(look))
	var body := JSON.stringify(HllSaveSamples.player().to_dict())
	HllSaveSamples.write_bytes(
		PATH, HllSaveSamples.envelope("player", body, HllSaveCodec.PLAYER_VERSION + 1)
	)
	screen.select(&"hair", &"hair_tuft_1")
	assert_int(screen.done()).is_equal(ERR_FILE_UNRECOGNIZED)
	assert_array(finished).is_empty()
	assert_str(screen.feedback()).contains("Could not save")
	assert_str(screen.select(&"hair", &"hair_tuft_2")).is_empty()


func test_a_character_saved_before_comes_back_with_the_same_choices_selected() -> void:
	var first := _screen()
	first.select(&"hair", &"hair_tuft_2")
	first.select(&"headwear", &"hat_beanie")
	first.select_color(&"hair", 2)
	assert_int(first.done()).is_equal(OK)
	var player := HllPlayerData.load_or_default(PATH)
	var second: HllCustomize = SCENE.instantiate()
	second.composer = HllIdentityFixture.shipped()
	second.player = player
	second.player_path = PATH
	add_child(auto_free(second))
	assert_bool(second.look.equals(first.look)).is_true()
	assert_bool(second.option_button(&"headwear", &"hat_beanie").button_pressed).is_true()
	assert_bool(second.swatch_button(&"hair", 2).button_pressed).is_true()


# --- content that has gone missing --------------------------------------------------


func test_a_saved_character_with_missing_parts_opens_repaired_and_says_so() -> void:
	var saved := (
		HllLook
		. default_look()
		. with_part(&"outfit", &"outfit_from_a_later_build")
		. with_part(&"hair", &"hair_tuft_1")
	)
	var screen := _screen(saved)
	assert_str(screen.look.part_id(&"outfit")).is_equal("outfit_onesie")
	assert_str(screen.look.part_id(&"hair")).is_equal("hair_tuft_1")
	assert_str(screen.feedback()).contains("gone")
	assert_bool(HllIdentityFixture.shipped().check(screen.look).ok()).is_true()
	assert_bool(screen.option_button(&"outfit", &"outfit_onesie").button_pressed).is_true()
	assert_bool(FileAccess.file_exists(PATH)).is_false()
	assert_bool(screen.player.look.equals(saved)).is_true()


func test_a_screen_with_no_content_still_opens_without_a_crash() -> void:
	var screen: HllCustomize = SCENE.instantiate()
	screen.composer = HllIdentityFixture.composer_of([])
	screen.composer.warn = func(_message: String) -> void: pass
	screen.player = HllPlayerData.new()
	screen.player_path = PATH
	add_child(auto_free(screen))
	assert_object(screen.preview()).is_not_null()
	assert_int(screen.preview().layer_count()).is_equal(0)
	assert_str(screen.select(&"hair", &"hair_tuft_1")).is_not_empty()
	assert_int(screen.done()).is_equal(ERR_INVALID_DATA)
	assert_bool(FileAccess.file_exists(PATH)).is_false()


func test_open_can_load_another_player_into_a_screen_that_is_already_up() -> void:
	var screen := _screen()
	var other := HllPlayerData.new()
	other.look = HllLook.default_look().with_part(&"face", &"face_scared")
	screen.open(other, PATH)
	assert_str(screen.look.part_id(&"face")).is_equal("face_scared")
	assert_bool(screen.option_button(&"face", &"face_scared").button_pressed).is_true()
	assert_bool(screen.preview().plan().art_ids().has(&"baby_face_scared")).is_true()
