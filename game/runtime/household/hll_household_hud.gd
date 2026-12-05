class_name HllHouseholdHud
extends Control
## Suspicion meter with a parent-face icon, crib strike icons, sun-dial clock,
## speech-bubble prompts and the comic line banner. Pure display:
## HllHousehold pushes values in.

var suspicion: float = 0.0
var caught: int = 0
## 0 at dawn, 1 at the end of the day. Negative hides the sun-dial.
var day_fraction: float = 0.0
var seconds_left: float = 0.0
var night: bool = false
var prompt: String = ""
## Screen point the prompt bubble points at. Negative x puts it at the bottom.
var prompt_anchor: Vector2 = Vector2(-1.0, -1.0)
var banner: String = ""
var hint: String = ""

var _banner_left: float = 0.0
var _banner_t: float = 0.0
var _shown_suspicion: float = 0.0
var _t: float = 0.0
var _last_caught: int = 0
var _strike_t: float = 10.0
var _chip_box: StyleBoxFlat
var _bar_box: StyleBoxFlat
var _fill_box: StyleBoxFlat
var _vignette: GradientTexture2D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip_box = _make_box(Palette.UI_PANEL, 16)
	_bar_box = _make_box(Palette.UI_PANEL, 16)
	_fill_box = StyleBoxFlat.new()
	_fill_box.set_corner_radius_all(12)
	_vignette = GradientTexture2D.new()
	_vignette.width = 256
	_vignette.height = 256
	_vignette.fill = GradientTexture2D.FILL_RADIAL
	_vignette.fill_from = Vector2(0.5, 0.5)
	_vignette.fill_to = Vector2(1.0, 0.5)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray(
		[Color(Palette.INK, 0.0), Color(Palette.INK, 0.0), Color(Palette.INK, 0.88)]
	)
	_vignette.gradient = grad


func _make_box(fill: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = Palette.INK
	box.set_border_width_all(int(Palette.OUTLINE_PX))
	box.set_corner_radius_all(radius)
	return box


func show_banner(text: String, seconds: float = 2.2) -> void:
	banner = text
	_banner_left = seconds
	_banner_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	_banner_t += delta
	_strike_t += delta
	_banner_left = maxf(_banner_left - delta, 0.0)
	_shown_suspicion = lerpf(_shown_suspicion, suspicion, 1.0 - exp(-8.0 * delta))
	if caught > _last_caught:
		_strike_t = 0.0
	_last_caught = caught
	queue_redraw()


func _suspicion_fraction() -> float:
	return clampf(_shown_suspicion / HllHouseholdRules.SUSPICION_MAX, 0.0, 1.0)


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var panel: Color = Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL
	var text: Color = Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT
	_draw_vignette()
	_draw_suspicion(font, panel)
	_draw_strikes()
	if day_fraction >= 0.0:
		_draw_sundial(font, panel, text)
	if prompt != "":
		_draw_prompt(font, panel, text)
	if _banner_left > 0.0 and banner != "":
		_draw_banner(font)
	if hint != "":
		_draw_hint(font)


func _draw_vignette() -> void:
	if night:
		draw_texture_rect(_vignette, Rect2(Vector2.ZERO, size), false)
	var frac: float = _suspicion_fraction()
	if frac > 0.7:
		var danger: float = (frac - 0.7) / 0.3 * (0.18 + 0.08 * sin(_t * 8.0))
		draw_texture_rect(
			_vignette, Rect2(Vector2.ZERO, size), false, Color(Palette.MISS, danger * 3.0)
		)


func _fill_color(frac: float) -> Color:
	var col: Color = Palette.GOOD.lerp(Palette.ONESIE[5], clampf(frac * 2.0, 0.0, 1.0))
	return col.lerp(Palette.MISS, clampf(frac * 2.0 - 1.0, 0.0, 1.0))


func _draw_suspicion(font: Font, panel: Color) -> void:
	var frac: float = _suspicion_fraction()
	var bar := Rect2(80, 24, 196, 34)
	var jitter := Vector2.ZERO
	if frac > 0.75:
		jitter = Vector2(sin(_t * 45.0) * 1.8, cos(_t * 37.0) * 1.2)
	# Meter body and fill.
	_bar_box.bg_color = panel
	draw_style_box(_bar_box, bar)
	var inner: Rect2 = bar.grow(-4.0)
	if frac > 0.01:
		var wobble: float = sin(_t * 7.0) * 1.6 * (0.4 + frac)
		var fill_w: float = maxf(inner.size.x * frac, 22.0)
		var fill := Rect2(inner.position + jitter, Vector2(fill_w, inner.size.y + wobble))
		fill.position.y -= wobble * 0.5
		var col: Color = _fill_color(frac)
		_fill_box.bg_color = col
		draw_style_box(_fill_box, fill)
		# Gloss and a shine that slides along the fill.
		_fill_box.bg_color = Color(Color.WHITE, 0.3)
		draw_style_box(
			_fill_box, Rect2(fill.position + Vector2(5, 3), Vector2(fill.size.x - 10, 7))
		)
		var shine_x: float = fill.position.x + fposmod(_t * 60.0, fill.size.x + 30.0) - 10.0
		var shine := Rect2(shine_x, fill.position.y, 10.0, fill.size.y).intersection(fill)
		if shine.size.x > 0.0:
			draw_rect(shine, Color(Color.WHITE, 0.25))
	_draw_outlined_text(font, "SUSPICION", Vector2(94, 46), 15, Palette.UI_PANEL)
	# Parent face icon: reddens and shakes as suspicion rises.
	var c := Vector2(50, 42) + jitter * 1.5
	var pulse: float = 1.0 + 0.06 * sin(_t * 9.0) * frac
	draw_circle(c, 33.0 * pulse, Palette.INK)
	draw_circle(c, 29.0 * pulse, panel.lerp(Palette.MISS, frac * 0.55))
	var head: Texture2D = HllHouseArt.character(&"parent", 0.5)
	var scale_head: float = head.get_width() / 128.0
	var region := Rect2(Vector2(34.0, 2.0) * scale_head, Vector2(60.0, 62.0) * scale_head)
	draw_texture_rect_region(
		head, Rect2(c - Vector2(25, 26) * pulse, Vector2(50, 52) * pulse), region
	)
	if frac > 0.55:
		# Angry brows.
		draw_line(c + Vector2(-17, -11), c + Vector2(-4, -5), Palette.INK, 4.0)
		draw_line(c + Vector2(17, -11), c + Vector2(4, -5), Palette.INK, 4.0)


## A line of text with a plum outline so it reads on any background.
func _draw_outlined_text(font: Font, msg: String, pos: Vector2, font_size: int, col: Color) -> void:
	draw_string_outline(font, pos, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 7, Palette.INK)
	draw_string(font, pos, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


func _draw_strikes() -> void:
	var tex: Texture2D = HllHouseArt.prop(&"crib", 0.27)
	for i in range(HllHouseholdRules.CATCH_LIMIT):
		var origin := Vector2(86 + i * 62, 70)
		var struck: bool = i < caught
		var s: float = 1.0
		if struck and i == caught - 1:
			s = 1.0 + 0.5 * exp(-6.0 * _strike_t) * cos(18.0 * _strike_t)
		var rect := Rect2(origin, Vector2(54, 40))
		var center: Vector2 = rect.get_center()
		draw_set_transform(center, 0.0, Vector2(s, s))
		var tint := Color(Color.WHITE) if struck else Color(0.75, 0.7, 0.9, 0.5)
		draw_texture_rect(tex, Rect2(-rect.size * 0.5, rect.size), false, tint)
		if struck:
			draw_circle(Vector2(18, -12), 12.0, Palette.INK)
			draw_circle(Vector2(18, -12), 9.0, Palette.MISS)
			draw_rect(Rect2(16.5, -18, 3, 8), Palette.UI_PANEL)
			draw_circle(Vector2(18, -6), 1.8, Palette.UI_PANEL)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sundial(font: Font, panel: Color, text: Color) -> void:
	var c := Vector2(size.x - 90.0, 78.0)
	draw_circle(c, 56.0, Palette.INK)
	draw_circle(c, 52.0, panel)
	draw_arc(c, 40.0, PI, TAU, 24, Palette.INK_SOFT, 3.0)
	var frac: float = clampf(day_fraction, 0.0, 1.0)
	var angle: float = PI + PI * frac
	var sun: Vector2 = c + Vector2.from_angle(angle) * 40.0
	var sun_col: Color = Palette.PERFECT.lerp(Palette.DAY_ACCENT, frac)
	draw_circle(sun, 13.0, Palette.INK)
	draw_circle(sun, 10.0 + sin(_t * 6.0), sun_col)
	var secs: int = ceili(seconds_left)
	draw_string(
		font, c + Vector2(-20, 30), "%d s" % secs, HORIZONTAL_ALIGNMENT_CENTER, 40, 18, text
	)


## A speech-bubble chip with a key cap. Points at the anchor when there is one.
func _draw_prompt(font: Font, panel: Color, text: Color) -> void:
	var key: String = ""
	var msg: String = prompt
	if prompt.begins_with("E  "):
		key = "E"
		msg = prompt.substr(3)
	var font_size: int = 22
	var text_w: float = font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var key_w: float = 34.0 if key != "" else 0.0
	var width: float = text_w + 34.0 + key_w
	var anchored: bool = prompt_anchor.x >= 0.0
	var center: Vector2 = Vector2(size.x * 0.5, size.y - 66.0)
	if anchored:
		center = Vector2(
			clampf(prompt_anchor.x, width * 0.5 + 10.0, size.x - width * 0.5 - 10.0),
			clampf(prompt_anchor.y - 26.0, 110.0, size.y - 60.0)
		)
	var bob: float = sin(_t * 5.0) * 2.5
	var rect := Rect2(center - Vector2(width * 0.5, 22.0 - bob), Vector2(width, 44.0))
	_chip_box.bg_color = panel
	if anchored:
		var tip := Vector2(
			clampf(prompt_anchor.x, rect.position.x + 20.0, rect.end.x - 20.0), rect.end.y + 14.0
		)
		draw_colored_polygon(
			PackedVector2Array(
				[tip + Vector2(-14, -14), tip + Vector2(14, -14), tip + Vector2(0, 8)]
			),
			Palette.INK
		)
	draw_style_box(_chip_box, rect)
	if anchored:
		var tip2 := Vector2(
			clampf(prompt_anchor.x, rect.position.x + 20.0, rect.end.x - 20.0), rect.end.y + 14.0
		)
		draw_colored_polygon(
			PackedVector2Array(
				[tip2 + Vector2(-9, -9), tip2 + Vector2(9, -9), tip2 + Vector2(0, 2)]
			),
			panel
		)
	var x: float = rect.position.x + 17.0
	if key != "":
		var cap := Rect2(x - 6.0, rect.position.y + 7.0, 30.0, 30.0)
		_fill_box.bg_color = Palette.INK
		draw_style_box(_fill_box, cap)
		_fill_box.bg_color = Palette.UI_HIGHLIGHT
		draw_style_box(_fill_box, Rect2(cap.position + Vector2(2, 2), cap.size - Vector2(4, 8)))
		draw_string(
			font,
			cap.position + Vector2(0, 21),
			key,
			HORIZONTAL_ALIGNMENT_CENTER,
			cap.size.x,
			20,
			Palette.INK
		)
		x += key_w
	draw_string(
		font,
		Vector2(x, rect.position.y + 30.0),
		msg,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		text
	)


func _draw_banner(font: Font) -> void:
	var font_size: int = 24
	var width: float = (
		font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 48.0
	)
	var pop: float = clampf(_banner_t / 0.18, 0.0, 1.0)
	var s: float = (1.0 + 0.12 * sin(pop * PI)) * (0.5 + 0.5 * pop)
	var fade: float = clampf(_banner_left / 0.25, 0.0, 1.0)
	var center := Vector2(size.x * 0.5 + 20.0, 40.0)
	draw_set_transform(center, 0.0, Vector2(s, s))
	var rect := Rect2(Vector2(-width * 0.5, -25.0), Vector2(width, 50.0))
	_chip_box.bg_color = Color(Palette.UI_HIGHLIGHT, fade)
	_chip_box.border_color = Color(Palette.INK, fade)
	draw_style_box(_chip_box, rect)
	_chip_box.border_color = Palette.INK
	draw_string(
		font,
		Vector2(-width * 0.5 + 24.0, 11.0),
		banner,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		Color(Palette.INK, fade)
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_hint(font: Font) -> void:
	_draw_outlined_text(font, hint, Vector2(16, size.y - 14.0), 16, Palette.UI_PANEL)
