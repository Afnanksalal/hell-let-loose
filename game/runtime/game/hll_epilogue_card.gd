class_name HllEpilogueCard
extends Control
## The ending: the title of the ending the party earned and its epilogue, one line for each
## part of the story. The player reads it and goes on to the next generation.

signal continue_pressed

var continue_button: Button
var title_label: Label
var lines_label: RichTextLabel

var _panel: PanelContainer


## A card on `parent` for an ending.
static func open(parent: Control, title: String, lines: Array[String]) -> HllEpilogueCard:
	var card := HllEpilogueCard.new()
	parent.add_child(card)
	card.show_epilogue(title, lines)
	return card


## A card on `parent` for an ending the host told over the network: {title, lines}.
static func from_told(parent: Control, told: Dictionary) -> HllEpilogueCard:
	var lines: Array[String] = []
	for line: Variant in told.get("lines", []):
		lines.append(String(line))
	return open(parent, String(told.get("title", "")), lines)


## Builds the card for an ending (see HllWorldFront.epilogue_title and epilogue_lines).
func show_epilogue(title: String, lines: Array[String]) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, 2.0))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(880, 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_panel.add_child(column)
	title_label = HllUi.label(title, 40, Palette.PERFECT, 8)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title_label)
	lines_label = RichTextLabel.new()
	lines_label.bbcode_enabled = false
	lines_label.fit_content = true
	lines_label.custom_minimum_size = Vector2(820, 0)
	lines_label.text = "\n\n".join(lines)
	column.add_child(lines_label)
	continue_button = HllUi.button(
		HllContent.ui_text("epilogue.continue"), Palette.UI_HIGHLIGHT, Vector2(420, 56), "play"
	)
	continue_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	continue_button.pressed.connect(_on_continue)
	column.add_child(continue_button)
	continue_button.grab_focus.call_deferred()
	_panel.reset_size.call_deferred()
	var voice := HllVoice.get_voice()
	if voice != null:
		var parts: Array = [{"text": title, "speaker": &"narrator"}]
		for line in lines:
			parts.append({"text": line, "speaker": &"narrator"})
		voice.speak_plan(parts)


func _on_continue() -> void:
	var voice := HllVoice.get_voice()
	if voice != null:
		voice.stop()
	continue_pressed.emit()
