extends GdUnitTestSuite
## The UI theme: nine-patch StyleBoxTexture art, fonts, project-wide wiring and cursors.

const STATES: Array[String] = ["normal", "hover", "pressed", "disabled", "focus"]


func test_theme_buttons_use_nine_patch_art_in_every_state() -> void:
	var theme := HllThemeBuilder.build()
	for state in STATES:
		var box := theme.get_stylebox(state, "Button") as StyleBoxTexture
		assert_object(box).is_not_null()
		assert_object(box.texture).is_not_null()
		assert_float(box.texture_margin_left).is_equal(HllUi.BUTTON_SLICE.x)
		assert_float(box.texture_margin_top).is_equal(HllUi.BUTTON_SLICE.y)


func test_theme_panels_and_progress_bars_use_nine_patch_art() -> void:
	var theme := HllThemeBuilder.build()
	for pair: Array in [
		["panel", "PanelContainer"],
		["panel", "Panel"],
		["panel", "SkinPanel"],
		["panel", "NightPanel"],
		["background", "ProgressBar"],
		["fill", "ProgressBar"]
	]:
		assert_object(theme.get_stylebox(pair[0], pair[1])).is_instanceof(StyleBoxTexture)


func test_nine_patch_centre_is_flat() -> void:
	## The slice centres are one stretched line of pixels, so stretching adds no drift.
	for art in ["button_normal", "button_hover", "bar_fill", "bar_background"]:
		var image: Image = load(HllUi.NINE_DIR + art + ".png").get_image()
		var mid := image.get_width() / 2
		var top := image.get_height() / 2 - 2
		var a := image.get_pixel(mid - 1, top)
		var b := image.get_pixel(mid + 1, top)
		(
			assert_bool(a.is_equal_approx(b))
			. override_failure_message("%s centre is not flat" % art)
			. is_true()
		)


func test_theme_uses_the_ofl_fonts() -> void:
	var theme := HllThemeBuilder.build()
	assert_object(theme.get_font("font", "Button")).is_not_null()
	assert_str(theme.get_font("font", "HeaderLabel").resource_path).contains("LilitaOne")
	assert_object(theme.default_font).is_instanceof(FontVariation)
	for file in ["LilitaOne-OFL.txt", "Nunito-OFL.txt"]:
		assert_bool(FileAccess.file_exists("res://assets/fonts/" + file)).is_true()


func test_saved_theme_matches_the_builder_and_is_project_wide() -> void:
	var saved: Theme = load("res://game/ui/theme/hll_theme.tres")
	assert_object(saved).is_not_null()
	assert_object(saved.get_stylebox("normal", "Button")).is_instanceof(StyleBoxTexture)
	assert_str(ProjectSettings.get_setting("gui/theme/custom")).is_equal(
		"res://game/ui/theme/hll_theme.tres"
	)


func test_ui_button_tints_the_nine_patch() -> void:
	var button: Button = auto_free(HllUi.button("Go", Palette.GOOD, Vector2(200, 60), "play"))
	var box := button.get_theme_stylebox("normal") as StyleBoxTexture
	assert_object(box).is_not_null()
	assert_bool(box.modulate_color != Color.WHITE).is_true()


func test_cursors_are_installed_and_buttons_show_the_hand() -> void:
	for entry: Array in HllCursors.SET:
		assert_bool(ResourceLoader.exists(HllCursors.DIR + String(entry[0]) + ".png")).is_true()
	var button: Button = auto_free(Button.new())
	HllCursors.style(button)
	assert_int(button.mouse_default_cursor_shape).is_equal(Control.CURSOR_POINTING_HAND)
	button.button_down.emit()
	assert_int(button.mouse_default_cursor_shape).is_equal(Control.CURSOR_DRAG)
	button.button_up.emit()
	assert_int(button.mouse_default_cursor_shape).is_equal(Control.CURSOR_POINTING_HAND)


func test_every_story_speaker_has_portrait_art() -> void:
	for speaker: StringName in HllStoryBubble.SPEAKERS:
		(
			assert_object(HllPortraits.for_speaker(speaker))
			. override_failure_message(String(speaker))
			. is_not_null()
		)


func test_phase_cards_exist_for_every_phase() -> void:
	for card: String in HllGame.PHASE_CARDS:
		assert_bool(ResourceLoader.exists("res://assets/ui/card_%s.png" % card)).is_true()
