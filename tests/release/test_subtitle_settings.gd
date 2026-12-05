extends GdUnitTestSuite
## Subtitle size and contrast: the style helpers, the saved settings, the pause menu rows
## and what the story bubble draws.

const PATH: String = "user://test_subtitle_settings.cfg"

var _scale_before: float
var _contrast_before: bool


func before_test() -> void:
	_scale_before = HllSettings.subtitle_scale
	_contrast_before = HllSettings.subtitle_high_contrast
	HllSettings.subtitle_scale = 1.0
	HllSettings.subtitle_high_contrast = false


func after_test() -> void:
	HllSettings.subtitle_scale = _scale_before
	HllSettings.subtitle_high_contrast = _contrast_before
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)


func test_a_value_lands_on_the_nearest_size_step() -> void:
	assert_float(HllSubtitleStyle.nearest_scale(1.0)).is_equal(1.0)
	assert_float(HllSubtitleStyle.nearest_scale(1.3)).is_equal(1.25)
	assert_float(HllSubtitleStyle.nearest_scale(1.8)).is_equal(2.0)
	assert_float(HllSubtitleStyle.nearest_scale(-4.0)).is_equal(1.0)
	assert_float(HllSubtitleStyle.nearest_scale(900.0)).is_equal(2.0)


func test_a_damaged_size_falls_back_to_normal() -> void:
	assert_float(HllSubtitleStyle.nearest_scale(NAN)).is_equal(1.0)
	assert_float(HllSubtitleStyle.nearest_scale(INF)).is_equal(1.0)
	assert_int(HllSubtitleStyle.scale_index(1.5)).is_equal(2)


func test_font_size_follows_the_scale() -> void:
	assert_int(HllSubtitleStyle.font_size(24, 1.0)).is_equal(24)
	assert_int(HllSubtitleStyle.font_size(24, 1.5)).is_equal(36)
	assert_int(HllSubtitleStyle.font_size(20, 2.0)).is_equal(40)


func test_contrast_ratio_matches_the_known_extremes() -> void:
	assert_float(HllSubtitleStyle.contrast_ratio(Color.BLACK, Color.WHITE)).is_equal_approx(
		21.0, 0.01
	)
	assert_float(HllSubtitleStyle.contrast_ratio(Color.WHITE, Color.WHITE)).is_equal_approx(
		1.0, 0.001
	)
	assert_float(HllSubtitleStyle.contrast_ratio(Color("#777777"), Color.WHITE)).is_between(
		4.4, 4.6
	)


func test_settings_are_saved_and_loaded() -> void:
	HllSettings.subtitle_scale = 1.5
	HllSettings.subtitle_high_contrast = true
	assert_int(HllSettings.save_settings(PATH)).is_equal(OK)
	HllSettings.subtitle_scale = 1.0
	HllSettings.subtitle_high_contrast = false
	HllSettings.load_settings(PATH)
	assert_float(HllSettings.subtitle_scale).is_equal(1.5)
	assert_bool(HllSettings.subtitle_high_contrast).is_true()


func test_damaged_saved_values_do_not_break_loading() -> void:
	var file := ConfigFile.new()
	file.set_value("accessibility", "subtitle_scale", "huge")
	file.set_value("accessibility", "subtitle_high_contrast", "yes")
	file.save(PATH)
	HllSettings.load_settings(PATH)
	assert_float(HllSettings.subtitle_scale).is_equal(1.0)
	assert_bool(HllSettings.subtitle_high_contrast).is_false()
	file.set_value("accessibility", "subtitle_scale", 12345.0)
	file.save(PATH)
	HllSettings.load_settings(PATH)
	assert_float(HllSettings.subtitle_scale).is_equal(2.0)


func test_the_pause_menu_shows_the_settings_and_changes_them() -> void:
	var menu: HllPauseMenu = auto_free(HllPauseMenu.new())
	add_child(menu)
	await get_tree().process_frame
	assert_float(menu.subtitle_size_slider.value).is_equal(0.0)
	menu.subtitle_size_slider.value = 3.0
	assert_float(HllSettings.subtitle_scale).is_equal(2.0)
	menu.subtitle_contrast_box.button_pressed = true
	assert_bool(HllSettings.subtitle_high_contrast).is_true()
	assert_str(menu._subtitle_size_label.text).contains("200%")


func test_the_story_bubble_draws_the_chosen_size_and_contrast() -> void:
	var bubble: HllStoryBubble = auto_free(HllStoryBubble.new())
	bubble.instant = true
	add_child(bubble)
	await get_tree().process_frame
	var labels: Array[String] = ["Go"]
	bubble.show_story("Plain narration.", labels, false)
	assert_int(bubble._text.get_theme_font_size("normal_font_size")).is_equal(24)
	HllSettings.subtitle_scale = 1.5
	HllSettings.subtitle_high_contrast = true
	bubble.show_story("Large narration.", labels, true)
	assert_int(bubble._text.get_theme_font_size("normal_font_size")).is_equal(36)
	assert_int(bubble._text.get_theme_font_size("italics_font_size")).is_equal(30)
	assert_object(bubble._text.get_theme_color("default_color")).is_equal(
		HllSubtitleStyle.HIGH_TEXT
	)
	assert_object(bubble._panel.get_theme_stylebox("panel")).is_instanceof(StyleBoxFlat)
