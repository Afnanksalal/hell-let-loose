class_name HllUi
extends RefCounted
## Small UI builders shared by the title, story bubble and results card, so every
## button and panel bounces and outlines the same way.

const UI_DIR := "res://assets/ui/"
const ICON_DIR := "res://assets/ui/icons/"
## Nine-slice margins of panel.svg. The bottom is taller so its stitch line is not stretched.
const PANEL_SLICE := Vector4(48, 48, 48, 64)
const THEME: Theme = preload("res://game/ui/theme/hll_theme.tres")


static func box(
	fill: Color, radius: int = 22, margin: int = 14, shadow: float = 6.0
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = Palette.INK
	style.set_border_width_all(int(Palette.OUTLINE_PX))
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(margin)
	style.shadow_color = Color(Palette.INK, 0.4)
	style.shadow_offset = Vector2(0, shadow)
	style.shadow_size = 1
	return style


## A frame from `assets/ui/<name>.svg`. See HllSkinBox.
static func skin(
	svg: String, slice: Vector4 = Vector4(48, 48, 48, 48), pad: Vector4 = Vector4.ZERO
) -> HllSkinBox:
	return HllSkinBox.make(UI_DIR + svg + ".svg", slice, pad)


## An icon texture (96 px art, drawn at 48 px in game).
static func icon_texture(icon_name: String) -> Texture2D:
	return HllHouseArt.texture(ICON_DIR + icon_name + ".svg", HllSkinBox.ART_SCALE)


## An icon that fills a square slot of `px` pixels.
static func icon(icon_name: String, px: float = 40.0) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = icon_texture(icon_name)
	rect.custom_minimum_size = Vector2(px, px)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## A nine-slice panel box in the day (cream) or night (indigo) style.
static func panel_box(night: bool = false, pad: float = 10.0) -> HllSkinBox:
	return skin("panel_night" if night else "panel", PANEL_SLICE, Vector4.ONE * pad)


## The chunky yellow button art, with a light `color` tint, a hover bounce and a press squash.
## `icon_name` is an icon from assets/ui/icons shown left of the text.
static func button(
	text: String, color: Color, min_size: Vector2 = Vector2(320, 64), icon_name: String = ""
) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_ALL
	var tint := Color.WHITE.lerp(color, 0.3)
	var pad := Vector4(10, -10, 10, -10)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var art := (
			"button"
			if state == "normal"
			else "button_hover" if state == "focus" else "button_" + state
		)
		var box := skin(art, Vector4(48, 48, 48, 48), pad)
		box.tint = tint
		b.add_theme_stylebox_override(state, box)
	if icon_name != "":
		b.icon = icon_texture(icon_name)
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 36)
		b.add_theme_constant_override("h_separation", 10)
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(func() -> void: bounce(b, 1.07))
	b.mouse_exited.connect(func() -> void: bounce(b, 1.0))
	b.focus_entered.connect(func() -> void: bounce(b, 1.07))
	b.focus_exited.connect(func() -> void: bounce(b, 1.0))
	b.button_down.connect(func() -> void: bounce(b, 0.93, 0.08))
	b.button_up.connect(func() -> void: bounce(b, 1.07))
	return b


static func bounce(node: Control, target: float, time: float = 0.3) -> void:
	var tween := node.create_tween()
	(
		tween
		. tween_property(node, "scale", Vector2.ONE * target, time)
		. set_trans(Tween.TRANS_ELASTIC if time > 0.2 else Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_OUT)
	)


## Pops a control in from nothing with an overshoot.
static func pop_in(node: Control, delay: float = 0.0, time: float = 0.45) -> void:
	node.pivot_offset = node.size * 0.5
	node.scale = Vector2.ZERO
	var tween := node.create_tween()
	tween.tween_interval(delay)
	tween.tween_property(node, "scale", Vector2.ONE, time).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)


## An outlined label in the shared chunky style.
static func label(text: String, size: int, color: Color, outline: int = 8) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Palette.INK)
	l.add_theme_constant_override("outline_size", outline)
	return l


## The "CHEER!" note the helpers' perfect notes earn, popped over `root` and faded out.
static func cheer_note(root: Control, bonus: float) -> void:
	var note := label("CHEER! +%d%%" % roundi(bonus * 100.0), 36, Palette.PERFECT, 10)
	note.position = Vector2(380, 70)
	root.add_child(note)
	pop_in(note)
	var tween := note.create_tween()
	tween.tween_interval(0.9)
	tween.tween_property(note, "modulate:a", 0.0, 0.4)
	tween.tween_callback(note.queue_free)
