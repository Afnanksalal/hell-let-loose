class_name HllUi
extends RefCounted
## Small UI builders shared by the title, story bubble and results card, so every
## button and panel bounces and outlines the same way.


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


## A chunky colored button with hover bounce and a press squash.
static func button(text: String, color: Color, min_size: Vector2 = Vector2(320, 64)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", box(color, 22, 10))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.22), 22, 10))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.15), 22, 10, 0.0))
	b.add_theme_stylebox_override("focus", box(color.lightened(0.22), 22, 10))
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(func() -> void: bounce(b, 1.07))
	b.mouse_exited.connect(func() -> void: bounce(b, 1.0))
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
