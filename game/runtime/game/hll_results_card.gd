class_name HllResultsCard
extends Control
## The morning report: how the night went, what changed today, which memories
## grew or faded. Built from an HllLoopRules summary.

signal next_day_pressed
## The player wants to spend the night's haul (see HllWorkshop).
signal workshop_pressed
## The player wants to spend their stickers at today's stand (see HllLifeDesk).
signal stand_pressed

## night result -> [caption, caption color, grade sticker art]
const STAMPS := {
	"won": ["VICTORY!", Palette.GOOD, "grade_perfect"],
	"lost": ["NAP TIME...", Palette.MISS, "grade_miss"],
	"none": ["TUCKED IN", Palette.OK, "grade_ok"],
}
const STATE_COLORS := {
	"gained": Palette.GOOD,
	"fading": Palette.DAY_ACCENT,
	"forgotten": Palette.MISS,
}
const STATE_WORDS := {"gained": "stronger", "fading": "fading", "forgotten": "FORGOTTEN"}
## Stat label -> [icon, value that fills the bar].
const STAT_ART := {
	"Suspicion": ["suspicion", 100.0],
	"Clues": ["clue", 10.0],
	"Cookies eaten": ["cookie", 10.0],
	"Haunting": ["haunt", 10.0],
}
const BAR_SIZE := Vector2(104.0, 15.0)
## bar_frame.png is laid out at 400 x 56 with the track at (16, 16) and 368 x 24 inside.
const BAR_ART := Vector2(400.0, 56.0)

## Where the speaking elder stands (feet) and how tall.
const ELDER_FEET := Vector2(150, 1000)
const ELDER_HEIGHT := 380.0

var next_button: Button
var workshop_button: Button
var stand_button: Button
var narrator_line: String = ""
## The elder who speaks the morning's elder line, standing beside the card (null without one).
var elder_actor: HllRigActor = null

var _panel: PanelContainer
var _sticker: TextureRect
var _bars: Array[Control] = []
var _won: bool = false
var _grew: bool = false


## Whether the morning's facts say a baby grew up (HllGrowthDesk.notes).
static func _mentions_growth(facts: Array) -> bool:
	var marker := ""
	for piece: String in HllContent.ui_text("workshop.grew").split("%s"):
		if piece.strip_edges().length() > marker.strip_edges().length():
			marker = piece
	marker = marker.strip_edges()
	if marker == "":
		return false
	for fact: Variant in facts:
		if String(fact).contains(marker):
			return true
	return false


## Builds the card for `summary` (see HllLoopRules.build_summary).
func show_summary(summary: Dictionary, narration: String, button_text: String = "Next day") -> void:
	narrator_line = narration
	_won = String(summary.get("night", "")) == "won"
	_grew = _mentions_growth(summary.get("facts", []))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, 2.0))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(840, 0)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)
	column.add_child(_header(summary))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 26)
	column.add_child(columns)
	columns.add_child(_changes_column(summary))
	columns.add_child(_memory_column(summary))
	if narration != "":
		column.add_child(_quote(narration))
	workshop_button = HllUi.button(
		HllContent.ui_text("workshop.open"), Palette.DAY_ACCENT, Vector2(280, 56), "heart"
	)
	workshop_button.pressed.connect(workshop_pressed.emit)
	stand_button = HllUi.button(
		HllContent.ui_text("life.stand.open"), Palette.DAY_ACCENT, Vector2(280, 56), "heart"
	)
	stand_button.pressed.connect(stand_pressed.emit)
	var shops := HBoxContainer.new()
	shops.alignment = BoxContainer.ALIGNMENT_CENTER
	shops.add_theme_constant_override("separation", 16)
	shops.add_child(workshop_button)
	shops.add_child(stand_button)
	column.add_child(shops)
	next_button = HllUi.button(button_text, Palette.UI_HIGHLIGHT, Vector2(280, 56), "play")
	next_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	next_button.pressed.connect(next_day_pressed.emit)
	column.add_child(next_button)
	next_button.grab_focus.call_deferred()
	_panel.reset_size.call_deferred()
	_pop.call_deferred()
	_show_elder(summary.get("elder", {}))


## An elder of an earlier generation (HllCast.elder_rig) stands at the left of the card and says
## the line they had for this morning, lip-synced.
func _show_elder(elder: Variant) -> void:
	if not elder is Dictionary or not (elder as Dictionary).has("rig"):
		return
	var rig_id := StringName(String(elder["rig"]))
	var voice_id := HllCast.elder_voice(rig_id)
	elder_actor = HllRigActor.create(rig_id, ELDER_HEIGHT, [voice_id] as Array[StringName])
	if elder_actor == null:
		return
	elder_actor.name = "Elder"
	elder_actor.position = ELDER_FEET
	add_child(elder_actor)
	elder_actor.play_first([&"interact", &"idle"])
	var voice := HllVoice.get_voice()
	if voice != null:
		voice.speak_text(String(elder.get("line", "")), voice_id, "")


func _pop() -> void:
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.8, 0.8)
	var tween := _panel.create_tween()
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	_slam_sticker()
	for bar in _bars:
		var fill: Control = bar.get_node("Clip")
		var target: float = fill.size.x
		fill.size.x = 0.0
		(
			bar
			. create_tween()
			. tween_property(fill, "size:x", target, 0.7)
			. set_delay(0.35)
			. set_trans(Tween.TRANS_CUBIC)
			. set_ease(Tween.EASE_OUT)
		)


## The grade sticker lands late and big, like a stamp.
func _slam_sticker() -> void:
	_sticker.pivot_offset = _sticker.size * 0.5
	_sticker.scale = Vector2(2.4, 2.4)
	_sticker.modulate.a = 0.0
	var tween := _sticker.create_tween().set_parallel(true)
	(
		tween
		. tween_property(_sticker, "scale", Vector2.ONE, 0.45)
		. set_delay(0.3)
		. set_trans(Tween.TRANS_BACK)
		. set_ease(Tween.EASE_OUT)
	)
	tween.tween_property(_sticker, "modulate:a", 1.0, 0.1).set_delay(0.3)
	tween.chain().tween_callback(_celebrate)


## Pixel bursts once the sticker lands: confetti for a won night, a level-up for growth.
func _celebrate() -> void:
	if not is_inside_tree():
		return
	var at := _sticker.global_position - global_position + _sticker.size * 0.5
	if _won:
		HllFx.play(self, &"confetti", at, 1.5)
	if _grew:
		HllFx.play(self, &"level_up", at + Vector2(-240, 120), 1.25)


func _header(summary: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var title := HllUi.label(
		"MORNING REPORT  -  DAY %d" % int(summary["day"]), 34, Palette.DAY_ACCENT, 10
	)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var stamp: Array = STAMPS.get(summary["night"], STAMPS["none"])
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", -4)
	_sticker = TextureRect.new()
	_sticker.texture = HllHouseArt.texture(HllUi.UI_DIR + String(stamp[2]) + ".png", 0.5)
	_sticker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sticker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sticker.custom_minimum_size = Vector2(190, 76)
	_sticker.rotation = deg_to_rad(-5.0)
	holder.add_child(_sticker)
	var caption := HllUi.label(stamp[0], 24, stamp[1], 8)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	holder.add_child(caption)
	row.add_child(holder)
	return row


func _changes_column(summary: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	box.add_child(_section("What changed"))
	for row: Dictionary in summary["rows"]:
		var delta: float = float(row["to"]) - float(row["from"])
		var good := delta <= 0.0 if row["label"] == "Suspicion" else delta >= 0.0
		var art: Array = STAT_ART.get(row["label"], ["clue", 10.0])
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		line.add_child(HllUi.icon(String(art[0]), 30.0))
		var name_label := _plain(String(row["label"]), 21)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var color := Palette.GOOD.darkened(0.1) if good else Palette.DAY_ACCENT
		var max_value: float = art[1]
		line.add_child(_bar(float(row["to"]) / max_value, float(row["from"]) / max_value, color))
		var value := _plain("%d>%d" % [roundi(row["from"]), roundi(row["to"])], 20)
		value.custom_minimum_size = Vector2(58, 0)
		value.add_theme_color_override(
			"font_color", Color("#1f9d63") if good or is_zero_approx(delta) else Palette.DAY_ACCENT
		)
		line.add_child(value)
		box.add_child(line)
	for fact: String in summary["facts"]:
		var note := _plain(fact, 18)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size = Vector2(330, 0)
		box.add_child(note)
	return box


func _memory_column(summary: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	box.add_child(_section("Memory"))
	var rows: Array = summary["memory"]
	if rows.is_empty():
		box.add_child(_plain("Everything is still remembered.", 20))
	for row: Dictionary in rows:
		var color: Color = STATE_COLORS[row["state"]]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		line.add_child(HllUi.icon("memory", 30.0))
		var name_label := _plain(String(row["label"]), 20)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		line.add_child(_bar(float(row["after"]), float(row["before"]), color))
		var word := _plain(STATE_WORDS[row["state"]], 16)
		word.add_theme_color_override("font_color", color.darkened(0.25))
		word.custom_minimum_size = Vector2(76, 0)
		line.add_child(word)
		box.add_child(line)
	return box


## A bar from the art: frame, a trailing `before` bar when the value dropped, and the fill.
func _bar(value: float, before: float, color: Color) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = BAR_SIZE
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var unit: float = BAR_SIZE.x / BAR_ART.x
	holder.add_child(_bar_layer("bar_frame", Vector2.ZERO, BAR_ART * unit, Color.WHITE))
	var track := Vector2(16.0, 16.0) * unit
	var full := Vector2(368.0, 24.0) * unit
	value = clampf(value, 0.0, 1.0)
	if before > value:
		holder.add_child(
			_bar_layer("bar_lag", track, full, Color.WHITE, clampf(before, 0.0, 1.0), "Lag")
		)
	holder.add_child(_bar_layer("bar_fill", track, full, color, value, "Clip"))
	_bars.append(holder)
	return holder


func _bar_layer(
	art: String,
	at: Vector2,
	full: Vector2,
	color: Color,
	amount: float = 1.0,
	node_name: String = ""
) -> Control:
	var clip := Control.new()
	clip.clip_contents = true
	clip.position = at
	clip.size = Vector2(full.x * amount, full.y)
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if node_name != "":
		clip.name = node_name
	var image := TextureRect.new()
	image.texture = HllHouseArt.texture(HllUi.UI_DIR + art + ".png", 0.5)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE
	image.size = full
	image.modulate = color
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(image)
	return clip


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
