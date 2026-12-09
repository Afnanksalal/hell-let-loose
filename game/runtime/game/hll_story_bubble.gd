class_name HllStoryBubble
extends Control
## The narrator speech bubble: a typewriter line and numbered choice buttons.
## Emits `choice_picked(index)`; the owner decides what a pick means. A story
## without choices shows a single Continue button that picks index 0.

signal choice_picked(index: int)

const CHARS_PER_SECOND := 55.0
const SIDE_MARGIN := 40
const BOTTOM_MARGIN := 14
const CHAR_DIR := "res://assets/characters/"
## speaker -> [name tag, portrait art]. Narration is the bear; the baby shows a mood.
const SPEAKERS := {
	&"narrator": ["NARRATOR", "portrait_narrator"],
	&"baby_happy": ["BABY", "portrait_baby_happy"],
	&"baby_sneaky": ["BABY", "portrait_baby_sneaky"],
	&"baby_scared": ["BABY", "portrait_baby_scared"],
	&"baby_determined": ["BABY", "portrait_baby_determined"],
	&"parent": ["PARENT", "portrait_parent"],
	&"dog": ["DOG", "portrait_dog"],
}

var buttons: Array[Button] = []
var is_showing: bool = false
## Skips the typewriter and the button pop (tests).
var instant: bool = false

var _dim: ColorRect
var _panel: PanelContainer
var _text: RichTextLabel
var _choices: VBoxContainer
var _tag: Label
var _portrait: TextureRect
var _portrait_frame: PanelContainer
var _typing: Tween
var _locked: bool = false
var _night: bool = false
var _wait_note: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_dim = ColorRect.new()
	_dim.color = Color(Palette.INK, 0.4)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", SIDE_MARGIN)
	margin.add_theme_constant_override("margin_right", SIDE_MARGIN)
	margin.add_theme_constant_override("margin_bottom", BOTTOM_MARGIN)
	add_child(margin)
	_panel = PanelContainer.new()
	_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	margin.add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_panel.add_child(row)
	var who := VBoxContainer.new()
	who.add_theme_constant_override("separation", 0)
	who.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(who)
	_portrait_frame = PanelContainer.new()
	_portrait_frame.custom_minimum_size = Vector2(112, 112)
	_portrait_frame.add_theme_stylebox_override("panel", _frame_box(false))
	who.add_child(_portrait_frame)
	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_frame.add_child(_portrait)
	_tag = HllUi.label("NARRATOR", 22, Palette.UI_HIGHLIGHT, 8)
	_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	who.add_child(_tag)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(0, 72)
	_text.add_theme_font_size_override("normal_font_size", 24)
	_text.add_theme_font_size_override("bold_font_size", 24)
	_text.add_theme_font_size_override("italics_font_size", 20)
	column.add_child(_text)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 8)
	column.add_child(_choices)
	_wait_note = HllUi.label("Waiting for the others...", 24, Palette.UI_PANEL, 6)
	_wait_note.visible = false
	_wait_note.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_wait_note.position = Vector2(300, 40)
	add_child(_wait_note)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_showing or key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_SPACE or key.keycode == KEY_ENTER:
		if not _choices.visible:
			finish_typing()
		elif buttons.size() == 1:
			buttons[0].pressed.emit()
	elif key.keycode >= KEY_1 and key.keycode <= KEY_9:
		var i: int = key.keycode - KEY_1
		if i < buttons.size() and _choices.visible:
			buttons[i].pressed.emit()


## Shows narration and choices. `labels` empty means a single Continue button.
func show_story(
	text: String, labels: Array[String], night: bool = false, speaker: StringName = &"narrator"
) -> void:
	_night = night
	is_showing = true
	_locked = false
	visible = true
	_wait_note.visible = false
	var high := HllSettings.subtitle_high_contrast
	var ink := HllSubtitleStyle.text_color(night, high)
	var scale := HllSettings.subtitle_scale
	_text.add_theme_font_size_override(
		"normal_font_size", HllSubtitleStyle.font_size(HllSubtitleStyle.BASE_FONT_SIZE, scale)
	)
	_text.add_theme_font_size_override(
		"bold_font_size", HllSubtitleStyle.font_size(HllSubtitleStyle.BASE_FONT_SIZE, scale)
	)
	_text.add_theme_font_size_override(
		"italics_font_size", HllSubtitleStyle.font_size(HllSubtitleStyle.BASE_ITALIC_SIZE, scale)
	)
	_panel.add_theme_stylebox_override(
		"panel", HllSubtitleStyle.high_contrast_box() if high else _bubble_box(night)
	)
	_portrait_frame.add_theme_stylebox_override("panel", _frame_box(night))
	_set_speaker(speaker)
	for color_name in ["default_color", "font_selected_color"]:
		_text.add_theme_color_override(color_name, ink)
	_tag.add_theme_color_override(
		"font_color", Palette.NIGHT_GLOW if night else Palette.UI_HIGHLIGHT
	)
	_clear_choices()
	if labels.is_empty():
		labels = ["Continue"]
	for i in labels.size():
		_add_choice(i, labels[i])
	_text.text = text
	_text.visible_characters = 0
	_choices.visible = false
	if _typing != null:
		_typing.kill()
	_panel.reset_size.call_deferred()
	if instant:
		_text.visible_ratio = 1.0
		_reveal_choices()
		return
	var duration := maxf(0.25, float(_text.get_total_character_count()) / CHARS_PER_SECOND)
	_typing = create_tween()
	_typing.tween_property(_text, "visible_ratio", 1.0, duration)
	_typing.finished.connect(_reveal_choices)
	_pop_panel.call_deferred()


func hide_bubble() -> void:
	is_showing = false
	visible = false
	_clear_choices()


## A short "waiting" note shown instead of the bubble while other players catch up.
func show_waiting(on: bool) -> void:
	_wait_note.visible = on
	visible = on or is_showing
	_dim.visible = is_showing


func finish_typing() -> void:
	if _typing != null and _typing.is_valid():
		_typing.kill()
	_text.visible_ratio = 1.0
	_reveal_choices()


func is_typing() -> bool:
	return not _choices.visible and is_showing


func _reveal_choices() -> void:
	if _choices.visible:
		return
	_choices.visible = true
	_panel.reset_size.call_deferred()
	if not buttons.is_empty():
		buttons[0].grab_focus()
	if instant:
		return
	for i in buttons.size():
		HllUi.pop_in(buttons[i], 0.07 * i, 0.35)


## The speech bubble art; its tail sits in the bottom-left corner.
func _bubble_box(night: bool) -> HllSkinBox:
	var box := HllUi.skin(
		"speech_bubble_night" if night else "speech_bubble", Vector4(96, 48, 48, 96)
	)
	box.content_margin_left = 24.0
	box.content_margin_top = 24.0
	box.content_margin_right = 24.0
	box.content_margin_bottom = 38.0
	return box


func _frame_box(night: bool) -> HllSkinBox:
	var box := HllUi.skin("panel_night" if night else "panel", HllUi.PANEL_SLICE)
	box.set_content_margin_all(10.0)
	return box


func _set_speaker(speaker: StringName) -> void:
	var info: Array = SPEAKERS.get(speaker, SPEAKERS[&"narrator"])
	_tag.text = info[0]
	_portrait.texture = HllPortraits.for_speaker(speaker if SPEAKERS.has(speaker) else &"narrator")
	_portrait.pivot_offset = _portrait_frame.custom_minimum_size * 0.5
	if not instant:
		_portrait_frame.pivot_offset = _portrait_frame.custom_minimum_size * 0.5
		_portrait_frame.scale = Vector2(0.6, 1.3)
		(
			_portrait_frame
			. create_tween()
			. tween_property(_portrait_frame, "scale", Vector2.ONE, 0.5)
			. set_trans(Tween.TRANS_ELASTIC)
			. set_ease(Tween.EASE_OUT)
		)


func _pop_panel() -> void:
	_panel.pivot_offset = Vector2(_panel.size.x * 0.5, _panel.size.y)
	_panel.scale = Vector2(0.94, 0.88)
	var tween := _panel.create_tween()
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)


func _add_choice(index: int, label: String) -> void:
	var color := Palette.NIGHT_HAUNT.darkened(0.1) if _night else Palette.DAY_ACCENT
	var b := HllUi.button("%d. %s" % [index + 1, label], color, Vector2(0, 52))
	b.add_theme_font_size_override("font_size", 22)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.pressed.connect(_on_pressed.bind(index, b))
	_choices.add_child(b)
	buttons.append(b)


func _on_pressed(index: int, button: Button) -> void:
	if _locked:
		return
	_locked = true
	button.scale = Vector2(1.12, 0.82)
	HllUi.bounce(button, 1.0)
	choice_picked.emit(index)


func _clear_choices() -> void:
	for b in buttons:
		_choices.remove_child(b)
		b.queue_free()
	buttons.clear()
