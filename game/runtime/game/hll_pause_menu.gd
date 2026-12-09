class_name HllPauseMenu
extends Control
## The Esc menu: Resume, Settings (music and sfx sliders) and Back to title.
## Runs while the tree is paused, so it uses PROCESS_MODE_ALWAYS. The owner decides
## whether the game really pauses (solo) or keeps running (co-op).

signal resumed
signal title_requested

## Shown under the title; co-op cannot stop the other players.
var coop: bool = false
var resume_button: Button
var settings_button: Button
var title_button: Button
var music_slider: HSlider
var sfx_slider: HSlider
var voice_slider: HSlider
var subtitle_size_slider: HSlider
var subtitle_contrast_box: CheckBox

var _panel: PanelContainer
var _main_box: VBoxContainer
var _settings_box: VBoxContainer
var _subtitle_size_label: Label
var _subtitle_sample: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	create_tween().tween_property(dim, "color:a", 0.72, 0.25)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, 12.0))
	_panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_panel.add_child(column)
	var head_row := HBoxContainer.new()
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	head_row.add_theme_constant_override("separation", 12)
	head_row.add_child(HllUi.icon("pause", 56.0))
	head_row.add_child(HllUi.label("PAUSED", 54, Palette.UI_HIGHLIGHT, 12))
	column.add_child(head_row)
	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 12)
	column.add_child(_main_box)
	resume_button = _add_button(_main_box, "Resume", Palette.GOOD, resumed.emit, "play")
	settings_button = _add_button(
		_main_box, "Settings", Palette.UI_HIGHLIGHT, _show_settings, "settings"
	)
	title_button = _add_button(
		_main_box, "Back to title", Palette.DAY_ACCENT, title_requested.emit, "back"
	)
	if coop:
		var note := HllUi.label("The others keep playing.", 20, Palette.INK_SOFT, 0)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_main_box.add_child(note)
	_build_settings(column)
	# The panel only knows its size after layout, so pop in on the next frame.
	_panel.modulate.a = 0.0
	_open_bounce.call_deferred()
	resume_button.grab_focus.call_deferred()


func _open_bounce() -> void:
	_panel.modulate.a = 1.0
	HllUi.pop_in(_panel, 0.0, 0.5)


func _build_settings(column: VBoxContainer) -> void:
	_settings_box = VBoxContainer.new()
	_settings_box.add_theme_constant_override("separation", 10)
	_settings_box.visible = false
	column.add_child(_settings_box)
	music_slider = _add_slider_row("Music", "music", HllSettings.music_volume, _on_music_changed)
	sfx_slider = _add_slider_row("Sound effects", "sfx", HllSettings.sfx_volume, _on_sfx_changed)
	sfx_slider.drag_ended.connect(_on_sfx_released)
	voice_slider = _add_slider_row("Voices", "sfx", HllSettings.voice_volume, _on_voice_changed)
	voice_slider.drag_ended.connect(_on_voice_released)
	_build_subtitle_rows()
	_add_button(_settings_box, "Done", Palette.GOOD, _show_main, "back")


func _add_slider_row(text: String, icon_name: String, value: float, on_change: Callable) -> HSlider:
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 8)
	title.add_child(HllUi.icon(icon_name, 36.0))
	title.add_child(HllUi.label(text, 26, Palette.UI_PANEL, 8))
	_settings_box.add_child(title)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 34)
	slider.add_theme_stylebox_override("slider", HllUi.box(Color.WHITE, 10, 6, 0.0))
	slider.add_theme_stylebox_override("grabber_area", HllUi.box(Palette.DAY_ACCENT, 10, 6, 0.0))
	slider.add_theme_stylebox_override(
		"grabber_area_highlight", HllUi.box(Palette.UI_HIGHLIGHT, 10, 6, 0.0)
	)
	slider.value_changed.connect(on_change)
	_settings_box.add_child(slider)
	return slider


func _add_button(
	parent: Control, text: String, color: Color, action: Callable, icon_name: String
) -> Button:
	var button := HllUi.button(text, color, Vector2(380, 58), icon_name)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _show_settings() -> void:
	_main_box.visible = false
	_settings_box.visible = true
	HllUi.pop_in(_settings_box, 0.0, 0.35)
	music_slider.grab_focus()


func _show_main() -> void:
	HllSettings.save_settings()
	_settings_box.visible = false
	_main_box.visible = true
	settings_button.grab_focus()


func _on_music_changed(value: float) -> void:
	HllSettings.music_volume = value
	HllSettings.apply()


func _on_sfx_changed(value: float) -> void:
	HllSettings.sfx_volume = value
	HllSettings.apply()


func _on_sfx_released(_changed: bool) -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		audio.play_sfx(&"ui_click")


func _on_voice_changed(value: float) -> void:
	HllSettings.voice_volume = value
	HllSettings.apply()


## A narrator bark previews the new voice level.
func _on_voice_released(_changed: bool) -> void:
	var voice := get_node_or_null("/root/Voice") as HllVoice
	if voice != null:
		voice.bark(&"narrator", &"reaction")


## Saves the sliders no matter how the menu closes.
func _exit_tree() -> void:
	HllSettings.save_settings()


## Subtitle size and contrast, with a sample line that changes as the player chooses.
func _build_subtitle_rows() -> void:
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 8)
	_subtitle_size_label = HllUi.label("", 26, Palette.UI_PANEL, 8)
	title.add_child(_subtitle_size_label)
	_settings_box.add_child(title)
	subtitle_size_slider = HSlider.new()
	subtitle_size_slider.min_value = 0.0
	subtitle_size_slider.max_value = HllSubtitleStyle.SCALES.size() - 1
	subtitle_size_slider.step = 1.0
	subtitle_size_slider.value = HllSubtitleStyle.scale_index(HllSettings.subtitle_scale)
	subtitle_size_slider.custom_minimum_size = Vector2(0, 34)
	subtitle_size_slider.value_changed.connect(_on_subtitle_size_changed)
	_settings_box.add_child(subtitle_size_slider)
	subtitle_contrast_box = CheckBox.new()
	subtitle_contrast_box.text = HllContent.ui_text("settings.subtitle_contrast")
	subtitle_contrast_box.add_theme_font_size_override("font_size", 26)
	subtitle_contrast_box.add_theme_color_override("font_color", Palette.UI_PANEL)
	subtitle_contrast_box.button_pressed = HllSettings.subtitle_high_contrast
	subtitle_contrast_box.toggled.connect(_on_subtitle_contrast_toggled)
	_settings_box.add_child(subtitle_contrast_box)
	_subtitle_sample = Label.new()
	_subtitle_sample.text = HllContent.ui_text("settings.subtitle_sample")
	_subtitle_sample.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_sample.custom_minimum_size = Vector2(380, 0)
	_settings_box.add_child(_subtitle_sample)
	_refresh_subtitle_preview()


func _refresh_subtitle_preview() -> void:
	var percent := roundi(HllSettings.subtitle_scale * 100.0)
	_subtitle_size_label.text = (
		"%s: %s"
		% [
			HllContent.ui_text("settings.subtitle_size"),
			HllContent.ui_text("settings.size_value") % percent
		]
	)
	var high := HllSettings.subtitle_high_contrast
	_subtitle_sample.add_theme_font_size_override(
		"font_size",
		HllSubtitleStyle.font_size(HllSubtitleStyle.BASE_ITALIC_SIZE, HllSettings.subtitle_scale)
	)
	_subtitle_sample.add_theme_color_override(
		"font_color", HllSubtitleStyle.text_color(false, high)
	)
	var box := (
		HllSubtitleStyle.high_contrast_box() if high else HllUi.box(Palette.UI_PANEL, 14, 12, 0.0)
	)
	_subtitle_sample.add_theme_stylebox_override("normal", box)


func _on_subtitle_size_changed(value: float) -> void:
	HllSettings.subtitle_scale = HllSubtitleStyle.SCALES[clampi(
		roundi(value), 0, HllSubtitleStyle.SCALES.size() - 1
	)]
	_refresh_subtitle_preview()


func _on_subtitle_contrast_toggled(pressed: bool) -> void:
	HllSettings.subtitle_high_contrast = pressed
	_refresh_subtitle_preview()
