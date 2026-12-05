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

var _panel: PanelContainer
var _main_box: VBoxContainer
var _settings_box: VBoxContainer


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


func _show_main() -> void:
	HllSettings.save_settings()
	_settings_box.visible = false
	_main_box.visible = true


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


## Saves the sliders no matter how the menu closes.
func _exit_tree() -> void:
	HllSettings.save_settings()
