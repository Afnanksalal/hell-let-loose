class_name HllResultsCard
extends Control
## The morning report: how the night went, what changed today, which memories
## grew or faded. Built from an HllLoopRules summary.

signal next_day_pressed

const STAMPS := {
	"won": ["VICTORY!", Palette.GOOD],
	"lost": ["NAP TIME...", Palette.MISS],
	"none": ["TUCKED IN", Palette.OK],
}
const STATE_COLORS := {
	"gained": Palette.GOOD,
	"fading": Palette.DAY_ACCENT,
	"forgotten": Palette.MISS,
}
const STATE_WORDS := {"gained": "stronger", "fading": "fading", "forgotten": "FORGOTTEN"}

var next_button: Button
var narrator_line: String = ""

var _panel: PanelContainer


## Builds the card for `summary` (see HllLoopRules.build_summary).
func show_summary(summary: Dictionary, narration: String, button_text: String = "Next day") -> void:
	narrator_line = narration
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", HllUi.box(Palette.UI_PANEL, 28, 18))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(840, 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_panel.add_child(column)
	column.add_child(_header(summary))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 26)
	column.add_child(columns)
	columns.add_child(_changes_column(summary))
	columns.add_child(_memory_column(summary))
	if narration != "":
		column.add_child(_quote(narration))
	next_button = HllUi.button(button_text, Palette.UI_HIGHLIGHT, Vector2(280, 60))
	next_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	next_button.pressed.connect(next_day_pressed.emit)
	column.add_child(next_button)
	_panel.reset_size.call_deferred()
	_pop.call_deferred()


func _pop() -> void:
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.8, 0.8)
	var tween := _panel.create_tween()
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)


func _header(summary: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var title := HllUi.label(
		"MORNING REPORT  -  DAY %d" % int(summary["day"]), 34, Palette.DAY_ACCENT, 10
	)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var stamp: Array = STAMPS.get(summary["night"], STAMPS["none"])
	var word := HllUi.label(stamp[0], 34, stamp[1], 10)
	word.rotation = deg_to_rad(-4.0)
	word.pivot_offset = Vector2(80, 20)
	row.add_child(word)
	return row


func _changes_column(summary: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	box.add_child(_section("What changed"))
	for row: Dictionary in summary["rows"]:
		var delta: float = float(row["to"]) - float(row["from"])
		var good := delta <= 0.0 if row["label"] == "Suspicion" else delta >= 0.0
		var line := HBoxContainer.new()
		var name_label := _plain(String(row["label"]))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var value := _plain("%d -> %d" % [roundi(row["from"]), roundi(row["to"])])
		value.add_theme_color_override(
			"font_color", Color("#1f9d63") if good or is_zero_approx(delta) else Palette.DAY_ACCENT
		)
		line.add_child(value)
		box.add_child(line)
	for fact: String in summary["facts"]:
		var note := _plain(fact, 20)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(330, 0)
		box.add_child(note)
	return box


func _memory_column(summary: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	box.add_child(_section("Memory"))
	var rows: Array = summary["memory"]
	if rows.is_empty():
		box.add_child(_plain("Everything is still remembered.", 20))
	for row: Dictionary in rows:
		var color: Color = STATE_COLORS[row["state"]]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		var name_label := _plain(String(row["label"]), 22)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(90, 16)
		bar.max_value = 1.0
		bar.value = float(row["after"])
		bar.show_percentage = false
		bar.add_theme_stylebox_override("fill", HllUi.box(color, 6, 2, 0.0))
		bar.add_theme_stylebox_override("background", HllUi.box(Palette.UI_PANEL_NIGHT, 6, 2, 0.0))
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(bar)
		var word := _plain(STATE_WORDS[row["state"]], 18)
		word.add_theme_color_override("font_color", color.darkened(0.25))
		word.custom_minimum_size = Vector2(96, 0)
		line.add_child(word)
		box.add_child(line)
	return box


func _quote(text: String) -> Control:
	var label := _plain(text, 18)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(780, 0)
	label.add_theme_color_override("font_color", Palette.INK_SOFT)
	return label


func _section(text: String) -> Label:
	return HllUi.label(text, 26, Palette.UI_HIGHLIGHT, 8)


## Dark text on the cream panel (the theme default is cream with an outline).
func _plain(text: String, font_size: int = 24) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palette.INK)
	label.add_theme_constant_override("outline_size", 0)
	return label
