class_name HllSequenceView
extends Node2D
## Draws the picture of a fight sequence from its draw list (`HllFightSequence.visual`).
## Every kind describes itself in plain primitives (rect, circle, line, label) with
## fractional positions and palette ids, and this node maps them to pixels and colors.
## To re-skin the sequences, change `colors` or replace this node; the kinds do not change.

const AREA: Rect2 = Rect2(80, 60, 800, 420)
const LABEL_SIZE: int = 22
const CAPTION_Y: float = 40.0

## Palette id -> color. Ids a kind uses that are missing here draw as `fallback`.
var colors: Dictionary = default_colors()
var fallback: Color = Color.WHITE
var area: Rect2 = AREA
var sequence: HllFightSequence = null
## The sequence time to draw, in seconds.
var time: float = 0.0
var caption: String = ""
var banner: String = ""

var _font: Font = ThemeDB.fallback_font


static func default_colors() -> Dictionary:
	return {
		"text": Color.WHITE,
		"muted": Color("#9d92c4"),
		"panel": Palette.INK_SOFT,
		"good": Palette.NIGHT_GLOW,
		"bad": Palette.NIGHT_HAUNT,
		"warn": Color("#ffd23f"),
		"ally": Palette.MOONLIGHT,
		"enemy": Palette.NIGHT_HAUNT,
		"lane0": Palette.LANES[0],
		"lane1": Palette.LANES[1],
		"lane2": Palette.LANES[2],
		"lane3": Palette.LANES[3],
	}


func _process(_delta: float) -> void:
	if sequence != null:
		queue_redraw()


func _draw() -> void:
	draw_rect(area, Color(Palette.INK, 0.72))
	if sequence == null:
		return
	for item in sequence.visual(time):
		_draw_item(item)
	if not caption.is_empty():
		_label(Vector2(area.position.x + area.size.x * 0.5, CAPTION_Y), caption, 26, "text")
	if not banner.is_empty():
		_label(area.position + area.size * 0.5, banner, 44, "warn")


## The pixel position of a fractional point in the play area.
func point(x: float, y: float) -> Vector2:
	return area.position + Vector2(x * area.size.x, y * area.size.y)


func _color(item: Dictionary) -> Color:
	return colors.get(String(item.get("color", "text")), fallback)


func _draw_item(item: Dictionary) -> void:
	var color := _color(item)
	var origin := point(float(item.get("x", 0.0)), float(item.get("y", 0.0)))
	match String(item["shape"]):
		"rect":
			var size := Vector2(
				float(item.get("w", 0.0)) * area.size.x, float(item.get("h", 0.0)) * area.size.y
			)
			draw_rect(Rect2(origin, size), color)
		"circle":
			var radius := float(item.get("r", 0.03)) * area.size.x
			draw_circle(origin, radius, color)
			draw_arc(origin, radius, 0.0, TAU, 24, Palette.INK, 3.0)
		"line":
			var to := point(float(item.get("x2", 0.0)), float(item.get("y2", 0.0)))
			draw_line(origin, to, color, 5.0)
		"label":
			_label(
				origin, String(item.get("text", "")), LABEL_SIZE, String(item.get("color", "text"))
			)


func _label(at: Vector2, text: String, size: int, color_id: String) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var base := at - Vector2(width * 0.5, -float(size) * 0.35)
	draw_string_outline(_font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Palette.INK)
	draw_string(
		_font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colors.get(color_id, fallback)
	)
