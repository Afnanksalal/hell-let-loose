class_name HllHouseholdHud
extends Control
## Suspicion meter (bar art with a parent portrait), crib strike icons,
## sun-dial clock, speech-bubble chips (prompts and interaction lines) and
## the comic line banner. Pure display: HllHousehold pushes values in.

const UI_DIR: String = "res://assets/ui/"
const BAR_SCALE: float = 0.6
const BAR_POS: Vector2 = Vector2(78, 30)
## Bar art units (the art is laid out at 400 x 56 with a 368 x 24 track at 16, 16).
const TRACK_POS: Vector2 = Vector2(16, 16)
const TRACK_W: float = 368.0
const TRACK_H: float = 24.0
const STRIKE_PX: float = 28.0
const PORTRAIT_PX: float = 58.0
const CHIP_H: float = 76.0
## Where the bubble tail tip sits from the chip's left edge.
const CHIP_TAIL_X: float = 16.0
## Banner is kept between the suspicion bar and the sun-dial.
const BANNER_LEFT: float = 330.0
const NEED_BAR_W: float = 90.0
const NEED_ROW_PX: float = 22.0
const EXPLAIN_LINES_SHOWN: int = 3

var suspicion: float = 0.0
var caught: int = 0
## 0 at dawn, 1 at the end of the day. Negative hides the sun-dial.
var day_fraction: float = 0.0
var seconds_left: float = 0.0
var night: bool = false
var prompt: String = ""
## Icon file (in assets/ui/icons, no extension) shown on the prompt chip.
var prompt_icon: String = ""
## Screen point the prompt chip points at. Negative x puts it at the bottom.
var prompt_anchor: Vector2 = Vector2(-1.0, -1.0)
var banner: String = ""
var hint: String = ""
## How closely the household watches ("Relaxed", "Alert"...), shown by the suspicion bar.
var tier_label: String = ""
## The baby's needs (HllBabyNeeds.report rows with need, level, state, label).
var needs: Array = []
## Why the household watches as it does: the household's own sentences.
var explain: Array = []

var _banner_left: float = 0.0
var _banner_t: float = 0.0
var _shown_suspicion: float = 0.0
var _lag_suspicion: float = 0.0
var _punch: float = 0.0
var _t: float = 0.0
var _last_caught: int = 0
var _strike_t: float = 10.0
var _say_text: String = ""
var _say_icon: String = ""
var _say_anchor: Vector2 = Vector2.ZERO
var _say_left: float = 0.0
var _chip_tint: Color = Color.WHITE
var _say_t: float = 10.0
var _banner_box: StyleBoxFlat
var _fill_box: StyleBoxFlat
var _vignette: GradientTexture2D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box = StyleBoxFlat.new()
	_banner_box.bg_color = Palette.UI_HIGHLIGHT
	_banner_box.border_color = Palette.INK
	_banner_box.set_border_width_all(int(Palette.OUTLINE_PX))
	_banner_box.set_corner_radius_all(16)
	_fill_box = StyleBoxFlat.new()
	_fill_box.set_corner_radius_all(6)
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


func show_banner(text: String, seconds: float = 2.2) -> void:
	banner = text
	_banner_left = seconds
	_banner_t = 0.0


## A short speech chip that fades out, pointing at `anchor` (screen position).
func say(text: String, icon: String, anchor: Vector2, seconds: float = 1.7) -> void:
	_say_text = text
	_say_icon = icon
	_say_anchor = anchor
	_say_left = seconds
	_say_t = 0.0


func is_saying() -> bool:
	return _say_left > 0.0


func _process(delta: float) -> void:
	_t += delta
	_banner_t += delta
	_strike_t += delta
	_say_t += delta
	_banner_left = maxf(_banner_left - delta, 0.0)
	_say_left = maxf(_say_left - delta, 0.0)
	_punch = maxf(_punch - delta * 3.0, 0.0)
	var before: float = _shown_suspicion
	_shown_suspicion = lerpf(_shown_suspicion, suspicion, 1.0 - exp(-8.0 * delta))
	if _shown_suspicion > before + 0.02:
		_punch = 1.0
	# The lag bar trails behind the fill when suspicion drops.
	_lag_suspicion = maxf(_shown_suspicion, lerpf(_lag_suspicion, _shown_suspicion, delta * 1.6))
	if caught > _last_caught:
		_strike_t = 0.0
	_last_caught = caught
	queue_redraw()


func _suspicion_fraction() -> float:
	return clampf(_shown_suspicion / HllHouseholdRules.SUSPICION_MAX, 0.0, 1.0)


func _ui(file: String, art_scale: float) -> Texture2D:
	return HllHouseArt.texture(UI_DIR + file + ".png", art_scale)


## An icon from assets/ui/icons drawn into a square of `px` pixels.
func _icon(file: String, rect: Rect2, tint: Color = Color.WHITE) -> void:
	draw_texture_rect(_ui("icons/" + file, rect.size.x / 96.0), rect, false, tint)


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var panel: Color = Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL
	var text: Color = Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT
	_draw_vignette()
	_draw_suspicion(font)
	_draw_strikes()
	_draw_needs(font, text)
	if day_fraction >= 0.0:
		_draw_sundial(font, panel, text)
	if prompt != "" and not is_saying():
		var anchor := Vector2(size.x * 0.5 - 40.0, size.y - 34.0)
		if prompt_anchor.x >= 0.0:
			anchor = prompt_anchor
		_draw_chip(anchor + Vector2(0, sin(_t * 5.0) * 2.5), prompt, prompt_icon, 1.0, 1.0)
	if _say_left > 0.0 and _say_text != "":
		var fade: float = clampf(_say_left / 0.45, 0.0, 1.0)
		var pop: float = clampf(_say_t / 0.14, 0.0, 1.0)
		var s: float = (0.6 + 0.4 * pop) * (1.0 + 0.12 * sin(pop * PI))
		var drift := Vector2(0, -14.0 * (1.0 - exp(-3.0 * _say_t)))
		_draw_chip(_say_anchor + drift, _say_text, _say_icon, fade, s)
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


func _draw_suspicion(font: Font) -> void:
	var frac: float = _suspicion_fraction()
	var jitter := Vector2.ZERO
	if frac > 0.75:
		jitter = Vector2(sin(_t * 45.0) * 1.8, cos(_t * 37.0) * 1.2)
	var frame_size: Vector2 = Vector2(400.0, 56.0) * BAR_SCALE
	# The whole bar punches when suspicion climbs.
	var punch: float = 1.0 + 0.1 * _punch
	var bar_origin: Vector2 = BAR_POS + jitter
	draw_set_transform(bar_origin + frame_size * 0.5, 0.0, Vector2(punch, punch))
	var local: Vector2 = -frame_size * 0.5
	draw_texture_rect(_ui("bar_frame", BAR_SCALE), Rect2(local, frame_size), false)
	var track: Vector2 = local + TRACK_POS * BAR_SCALE
	var lag_frac: float = clampf(_lag_suspicion / HllHouseholdRules.SUSPICION_MAX, 0.0, 1.0)
	if lag_frac > frac + 0.01:
		_draw_track_part("bar_lag", lag_frac, track, Color(1.0, 1.0, 1.0, 0.85))
	if frac > 0.01:
		_draw_track_part("bar_fill", frac, track, _fill_color(frac))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_outlined_text(font, "SUSPICION", BAR_POS + Vector2(8, -2), 13, Palette.UI_PANEL)
	# Parent portrait: reddens and shakes as suspicion rises.
	var c := Vector2(14.0 + PORTRAIT_PX * 0.5, 8.0 + PORTRAIT_PX * 0.5) + jitter * 1.5
	var pulse: float = 1.0 + 0.06 * sin(_t * 9.0) * frac
	var tint: Color = Color.WHITE.lerp(Color(1.0, 0.62, 0.62), frac * 0.8)
	var half: float = PORTRAIT_PX * 0.5 * pulse
	var portrait: Texture2D = HllPortraits.grownup(HllCast.MOM if not night else HllCast.DAD)
	draw_texture_rect(
		portrait, Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0), false, tint
	)


## Draws the left `frac` of a bar track layer (fill or lag) with rounded art kept intact.
func _draw_track_part(file: String, frac: float, track: Vector2, tint: Color) -> void:
	var tex: Texture2D = _ui(file, BAR_SCALE)
	var per_unit: float = tex.get_width() / TRACK_W
	var width: float = clampf(TRACK_W * frac, TRACK_H, TRACK_W)
	draw_texture_rect_region(
		tex,
		Rect2(track, Vector2(width, TRACK_H) * BAR_SCALE),
		Rect2(0.0, 0.0, width * per_unit, TRACK_H * per_unit),
		tint
	)


## A line of text with a plum outline so it reads on any background.
func _draw_outlined_text(font: Font, msg: String, pos: Vector2, font_size: int, col: Color) -> void:
	draw_string_outline(font, pos, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 7, Palette.INK)
	draw_string(font, pos, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


## A neat row of crib icons under the bar: filled ones are strikes taken.
func _draw_strikes() -> void:
	var count: int = HllHouseholdRules.CATCH_LIMIT
	var plate := Rect2(BAR_POS.x - 2.0, 68.0, 8.0 + count * (STRIKE_PX + 6.0), 34.0)
	_fill_box.bg_color = Color(Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL, 0.7)
	draw_style_box(_fill_box, plate)
	for i in range(HllHouseholdRules.CATCH_LIMIT):
		var struck: bool = i < caught
		var s: float = 1.0
		if struck and i == caught - 1:
			s = 1.0 + 0.5 * exp(-6.0 * _strike_t) * cos(18.0 * _strike_t)
		var center := Vector2(BAR_POS.x + 14.0 + i * (STRIKE_PX + 6.0), 84.0)
		draw_set_transform(center, 0.0, Vector2(s, s))
		var rect := Rect2(Vector2(-STRIKE_PX, -STRIKE_PX) * 0.5, Vector2(STRIKE_PX, STRIKE_PX))
		_icon("crib_strike" if struck else "crib_strike_empty", rect)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The household's watch level and the baby's needs: a bar for each need that turns red
## when it runs low, the label of a need that needs attention, and the reason for the watch.
func _draw_needs(font: Font, text_color: Color) -> void:
	if tier_label != "":
		_draw_outlined_text(font, tier_label, BAR_POS + Vector2(150, -2), 13, Palette.UI_PANEL)
	var origin := Vector2(16.0, 118.0)
	for index in needs.size():
		var row: Dictionary = needs[index]
		var level: float = clampf(float(row.get("level", 0.0)), 0.0, 1.0)
		var low: bool = String(row.get("state", "")) == "low"
		var at := origin + Vector2(0.0, index * NEED_ROW_PX)
		_fill_box.bg_color = Color(Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL, 0.7)
		draw_style_box(_fill_box, Rect2(at, Vector2(NEED_BAR_W + 4.0, NEED_ROW_PX - 4.0)))
		var bar := Rect2(at + Vector2(2.0, 2.0), Vector2(NEED_BAR_W * level, NEED_ROW_PX - 8.0))
		draw_rect(bar, Palette.MISS if low else Palette.GOOD)
		var name_text: String = String(row.get("need", "")).capitalize()
		var label: String = String(row.get("label", ""))
		if label != "":
			name_text += " - " + label
		draw_string(
			font,
			at + Vector2(NEED_BAR_W + 10.0, NEED_ROW_PX - 8.0),
			name_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			13,
			text_color
		)
	var line_y: float = origin.y + needs.size() * NEED_ROW_PX + 14.0
	for index in mini(explain.size(), EXPLAIN_LINES_SHOWN):
		_draw_outlined_text(
			font,
			String(explain[index]),
			Vector2(origin.x, line_y + index * 16.0),
			12,
			Palette.UI_PANEL
		)


func _draw_sundial(font: Font, panel: Color, text: Color) -> void:
	var c := Vector2(size.x - 90.0, 78.0)
	draw_circle(c, 56.0, Palette.INK)
	draw_circle(c, 52.0, panel)
	draw_arc(c, 40.0, PI, TAU, 24, Palette.INK_SOFT, 3.0)
	var frac: float = clampf(day_fraction, 0.0, 1.0)
	var angle: float = PI + PI * frac
	var sun: Vector2 = c + Vector2.from_angle(angle) * 40.0
	var sun_size: float = 30.0 + sin(_t * 6.0) * 2.0
	_icon(
		"sun",
		Rect2(sun - Vector2(sun_size, sun_size) * 0.5, Vector2(sun_size, sun_size)),
		Color.WHITE.lerp(Palette.DAY_ACCENT, frac * 0.5)
	)
	var secs: int = ceili(seconds_left)
	draw_string(
		font, c + Vector2(-20, 30), "%d s" % secs, HORIZONTAL_ALIGNMENT_CENTER, 40, 18, text
	)


## Draws a nine-patch of the speech bubble art (tail at the bottom left).
func _draw_bubble(rect: Rect2) -> void:
	var tex: Texture2D = _ui("speech_bubble_night" if night else "speech_bubble", 0.5)
	var k: float = tex.get_width() / 240.0
	var src_x: Array[float] = [0.0, 96.0 * k, tex.get_width() - 48.0 * k, tex.get_width()]
	var src_y: Array[float] = [0.0, 48.0 * k, tex.get_height() - 96.0 * k, tex.get_height()]
	var dst_x: Array[float] = [
		rect.position.x, rect.position.x + 48.0, rect.end.x - 24.0, rect.end.x
	]
	var dst_y: Array[float] = [
		rect.position.y, rect.position.y + 24.0, rect.end.y - 48.0, rect.end.y
	]
	for row in range(3):
		for col in range(3):
			draw_texture_rect_region(
				tex,
				Rect2(
					dst_x[col], dst_y[row], dst_x[col + 1] - dst_x[col], dst_y[row + 1] - dst_y[row]
				),
				Rect2(
					src_x[col], src_y[row], src_x[col + 1] - src_x[col], src_y[row + 1] - src_y[row]
				),
				_chip_tint
			)


## A speech chip on the bubble art with an optional "E" key cap and an icon.
## `anchor` is where the tail tip points; `scale_amount` pops it in.
func _draw_chip(
	anchor: Vector2, msg: String, icon: String, alpha: float, scale_amount: float
) -> void:
	var font: Font = ThemeDB.fallback_font
	var key: String = ""
	var line: String = msg
	if msg.begins_with("E  "):
		key = "E"
		line = msg.substr(3)
	var text_color: Color = Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT
	var font_size: int = 20
	var text_w: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var width: float = 40.0 + text_w
	width += 34.0 if key != "" else 0.0
	width += 34.0 if icon != "" else 0.0
	width = maxf(width, 120.0)
	var pos := Vector2(
		clampf(anchor.x - CHIP_TAIL_X, 6.0, size.x - width - 6.0), maxf(anchor.y - CHIP_H, 78.0)
	)
	var pivot := Vector2(pos.x + CHIP_TAIL_X, pos.y + CHIP_H)
	_chip_tint = Color(Color.WHITE, alpha)
	draw_set_transform(pivot, 0.0, Vector2(scale_amount, scale_amount))
	var rect := Rect2(pos - pivot, Vector2(width, CHIP_H))
	_draw_bubble(rect)
	var x: float = rect.position.x + 22.0
	var mid_y: float = rect.position.y + 27.0
	if key != "":
		var cap := Rect2(x, mid_y - 13.0, 26.0, 26.0)
		_fill_box.bg_color = Color(Palette.INK, alpha)
		draw_style_box(_fill_box, cap)
		_fill_box.bg_color = Color(Palette.UI_HIGHLIGHT, alpha)
		draw_style_box(_fill_box, Rect2(cap.position + Vector2(2, 2), cap.size - Vector2(4, 7)))
		draw_string(
			font,
			cap.position + Vector2(0, 19),
			key,
			HORIZONTAL_ALIGNMENT_CENTER,
			cap.size.x,
			17,
			Color(Palette.INK, alpha)
		)
		x += 34.0
	if icon != "":
		_icon(icon, Rect2(x, mid_y - 15.0, 30.0, 30.0), _chip_tint)
		x += 34.0
	draw_string(
		font,
		Vector2(x, mid_y + 7.0),
		line,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		Color(text_color, alpha)
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_banner(font: Font) -> void:
	var font_size: int = 24
	var width: float = (
		font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 48.0
	)
	var pop: float = clampf(_banner_t / 0.18, 0.0, 1.0)
	var s: float = (1.0 + 0.12 * sin(pop * PI)) * (0.5 + 0.5 * pop)
	var fade: float = clampf(_banner_left / 0.25, 0.0, 1.0)
	var right_limit: float = size.x - 150.0 if day_fraction >= 0.0 else size.x - 20.0
	var center_x: float = clampf(
		size.x * 0.5 + 90.0, BANNER_LEFT + width * 0.5, maxf(right_limit - width * 0.5, 0.0)
	)
	draw_set_transform(Vector2(center_x, 40.0), 0.0, Vector2(s, s))
	var rect := Rect2(Vector2(-width * 0.5, -25.0), Vector2(width, 50.0))
	_banner_box.bg_color = Color(Palette.UI_HIGHLIGHT, fade)
	_banner_box.border_color = Color(Palette.INK, fade)
	draw_style_box(_banner_box, rect)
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
