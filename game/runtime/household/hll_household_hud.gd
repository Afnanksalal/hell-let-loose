class_name HllHouseholdHud
extends Control
## Suspicion meter, caught pips, sun-dial clock, interaction prompt and the
## comic line banner. Pure display: HllHousehold pushes values in.

var suspicion: float = 0.0
var caught: int = 0
## 0 at dawn, 1 at the end of the day. Negative hides the sun-dial.
var day_fraction: float = 0.0
var seconds_left: float = 0.0
var night: bool = false
var prompt: String = ""
var banner: String = ""
var hint: String = ""

var _banner_left: float = 0.0
var _shown_suspicion: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_banner(text: String, seconds: float = 2.2) -> void:
	banner = text
	_banner_left = seconds


func _process(delta: float) -> void:
	_t += delta
	_banner_left = maxf(_banner_left - delta, 0.0)
	_shown_suspicion = lerpf(_shown_suspicion, suspicion, 1.0 - exp(-8.0 * delta))
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var panel: Color = Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL
	var text: Color = Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT
	_draw_suspicion(font, panel, text)
	if day_fraction >= 0.0:
		_draw_sundial(font, panel, text)
	if prompt != "":
		_draw_pill(font, prompt, Vector2(size.x * 0.5, size.y - 70.0), panel, text, 24)
	if _banner_left > 0.0 and banner != "":
		_draw_pill(
			font, banner, Vector2(size.x * 0.5, 120.0), Palette.UI_HIGHLIGHT, Palette.INK, 30
		)
	if hint != "":
		draw_string(
			font,
			Vector2(16, size.y - 14),
			hint,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			16,
			Color(text, 0.85)
		)


func _draw_pill(
	font: Font, msg: String, center: Vector2, fill: Color, ink: Color, font_size: int
) -> void:
	var width: float = font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 40.0
	var rect := Rect2(center - Vector2(width * 0.5, 22.0), Vector2(width, 44.0))
	draw_rect(rect.grow(Palette.OUTLINE_PX), Palette.INK)
	draw_rect(rect, fill)
	draw_string(
		font, rect.position + Vector2(20, 31), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink
	)


func _draw_suspicion(font: Font, panel: Color, text: Color) -> void:
	var bar := Rect2(20, 20, 280, 26)
	draw_rect(bar.grow(Palette.OUTLINE_PX), Palette.INK)
	draw_rect(bar, panel)
	var frac: float = clampf(_shown_suspicion / HllHouseholdRules.SUSPICION_MAX, 0.0, 1.0)
	var col: Color = Palette.GOOD.lerp(Palette.PERFECT, clampf(frac * 2.0, 0.0, 1.0))
	col = col.lerp(Palette.MISS, clampf(frac * 2.0 - 1.0, 0.0, 1.0))
	var fill := Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y))
	if frac > 0.75:
		fill.position.x += sin(_t * 40.0) * 1.5
	draw_rect(fill, col)
	draw_string(font, Vector2(30, 40), "SUSPICION", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Palette.INK)
	for i in range(HllHouseholdRules.CATCH_LIMIT):
		var c := Vector2(32 + i * 34, 72)
		draw_circle(c, 14.0, Palette.INK)
		draw_circle(c, 10.0, Palette.MISS if i < caught else Color(panel, 0.8))
	draw_string(
		font, Vector2(130, 78), "caught", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(text, 0.9)
	)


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
