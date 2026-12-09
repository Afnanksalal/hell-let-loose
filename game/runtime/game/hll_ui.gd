class_name HllUi
extends RefCounted
## Small UI builders shared by the title, story bubble and results card, so every
## button and panel bounces and outlines the same way.

const UI_DIR := "res://assets/ui/"
## Nine-patch art, authored at in-game size (960 x 540 canvas pixels).
const NINE_DIR := "res://assets/ui/nine/"
## In-game pixels per art pixel of the 2x icons, logo and phase cards.
const ART_SCALE: float = 0.5
const ICON_DIR := "res://assets/ui/icons/"
## Nine-slice margins of panel.png. The bottom is taller so its stitch line is not stretched.
const PANEL_SLICE := Vector4(24, 24, 24, 32)
## Nine-patch margins of the button art: left, top, right, bottom.
const BUTTON_SLICE := Vector4(24, 22, 24, 22)
## Nine-patch margins of the speech bubble art; its tail sits in the bottom-left corner.
const BUBBLE_SLICE := Vector4(48, 24, 24, 48)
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


## A nine-patch frame from `assets/ui/nine/<art>.png`. `slice` is left, top, right, bottom;
## the content margins are the slice plus `pad`.
static func skin(
	art: String, slice: Vector4 = PANEL_SLICE, pad: Vector4 = Vector4.ZERO
) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = load(NINE_DIR + art + ".png")
	box.texture_margin_left = slice.x
	box.texture_margin_top = slice.y
	box.texture_margin_right = slice.z
	box.texture_margin_bottom = slice.w
	box.content_margin_left = slice.x + pad.x
	box.content_margin_top = slice.y + pad.y
	box.content_margin_right = slice.z + pad.z
	box.content_margin_bottom = slice.w + pad.w
	return box


## An icon texture (96 px art, drawn at 48 px in game).
static func icon_texture(icon_name: String) -> Texture2D:
	return HllHouseArt.texture(ICON_DIR + icon_name + ".png", ART_SCALE)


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
static func panel_box(night: bool = false, pad: float = 10.0) -> StyleBoxTexture:
	return skin("panel_night" if night else "panel_day", PANEL_SLICE, Vector4.ONE * pad)


## The button nine-patch for one state (normal, hover, pressed, disabled or focus).
static func button_box(state: String) -> StyleBoxTexture:
	return skin("button_" + state, BUTTON_SLICE, Vector4(10, -8, 10, -8))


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
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := button_box(state)
		box.modulate_color = tint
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
