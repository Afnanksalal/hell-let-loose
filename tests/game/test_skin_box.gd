extends GdUnitTestSuite
## The UI art skins: nine-slice frames, the theme wiring and the story portraits.


func test_make_sets_content_margins_from_the_slice() -> void:
	var box := HllSkinBox.make("res://assets/ui/button.svg", Vector4(48, 40, 48, 56), Vector4.ONE)
	assert_float(box.content_margin_left).is_equal(25.0)
	assert_float(box.content_margin_top).is_equal(21.0)
	assert_float(box.content_margin_bottom).is_equal(29.0)


func test_theme_buttons_and_panel_variations_use_the_art() -> void:
	var theme := HllThemeBuilder.build()
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		assert_object(theme.get_stylebox(state, "Button")).is_instanceof(HllSkinBox)
	assert_object(theme.get_stylebox("panel", "SkinPanel")).is_instanceof(HllSkinBox)
	assert_object(theme.get_stylebox("panel", "NightPanel")).is_instanceof(HllSkinBox)


func test_ui_button_and_icon_load_their_textures() -> void:
	var button: Button = auto_free(HllUi.button("Go", Palette.GOOD, Vector2(200, 60), "play"))
	assert_object(button.icon).is_not_null()
	assert_object(button.get_theme_stylebox("normal")).is_instanceof(HllSkinBox)


func test_every_story_speaker_has_portrait_art() -> void:
	for speaker: StringName in HllStoryBubble.SPEAKERS:
		var art: String = HllStoryBubble.SPEAKERS[speaker][1]
		assert_bool(ResourceLoader.exists("res://assets/characters/%s.svg" % art)).is_true()


func test_phase_cards_exist_for_every_phase() -> void:
	for card: String in HllGame.PHASE_CARDS:
		assert_bool(ResourceLoader.exists("res://assets/ui/card_%s.svg" % card)).is_true()
