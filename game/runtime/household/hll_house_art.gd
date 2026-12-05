class_name HllHouseArt
extends RefCounted
## Loads and draws the house SVG art. SVGs are rasterised at the size they
## are drawn, so the small characters stay crisp. Falls back to the imported
## texture when the raw file is not shipped (exported builds).

const HOUSE_DIR: String = "res://assets/environments/house/"
const CHAR_DIR: String = "res://assets/characters/"
## Every prop SVG keeps its ground shadow this many pixels above its bottom edge.
const FOOT: float = 10.0
## Native pixel size of each prop SVG.
const SIZES: Dictionary = {
	&"crib": Vector2(200, 150),
	&"vase_table": Vector2(100, 90),
	&"vase": Vector2(44, 70),
	&"vase_broken": Vector2(70, 40),
	&"toy_chest": Vector2(130, 100),
	&"cookie_jar": Vector2(50, 70),
	&"flashlight": Vector2(36, 70),
	&"rug_round": Vector2(360, 220),
	&"rug_runner": Vector2(680, 48),
	&"window_day": Vector2(130, 84),
	&"window_night": Vector2(130, 84),
	&"door": Vector2(76, 150),
	&"frame": Vector2(60, 70),
	&"plant": Vector2(70, 120),
	&"blocks": Vector2(100, 60),
	&"bookshelf": Vector2(130, 130),
	&"counter": Vector2(390, 130),
	&"fridge": Vector2(100, 150),
	&"table": Vector2(200, 130),
	&"chair": Vector2(60, 100),
}

static var _cache: Dictionary = {}


## A texture for an SVG, rasterised at `art_scale` when the file can be read.
static func texture(path: String, art_scale: float = 1.0) -> Texture2D:
	var key: String = "%s@%.3f" % [path, art_scale]
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_svg_from_string(FileAccess.get_file_as_string(path), art_scale) == OK:
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		tex = load(path) as Texture2D
	_cache[key] = tex
	return tex


static func prop(art: StringName, art_scale: float = 1.0) -> Texture2D:
	return texture(HOUSE_DIR + String(art) + ".svg", art_scale)


static func character(art: StringName, art_scale: float = 1.0) -> Texture2D:
	return texture(CHAR_DIR + String(art) + ".svg", art_scale)


## Draws a prop with its ground line (or its center, for wall props) at `at`.
static func draw_prop(
	canvas: CanvasItem,
	art: StringName,
	at: Vector2,
	art_scale: float = 1.0,
	flip: bool = false,
	centered: bool = false,
	mod: Color = Color.WHITE
) -> void:
	var size: Vector2 = SIZES[art] * art_scale
	var top_left: Vector2 = at - size * 0.5
	if not centered:
		top_left = at - Vector2(size.x * 0.5, size.y - FOOT * art_scale)
	var tex: Texture2D = prop(art, art_scale)
	if flip:
		canvas.draw_texture_rect(
			tex, Rect2(top_left + Vector2(size.x, 0.0), Vector2(-size.x, size.y)), false, mod
		)
	else:
		canvas.draw_texture_rect(tex, Rect2(top_left, size), false, mod)


## Draws a filled heart (two circles and a triangle).
static func draw_heart(canvas: CanvasItem, at: Vector2, size: float, color: Color) -> void:
	var r: float = size * 0.27
	canvas.draw_circle(at + Vector2(-r, -r * 0.4), r + 2.0, Palette.INK)
	canvas.draw_circle(at + Vector2(r, -r * 0.4), r + 2.0, Palette.INK)
	var tri := PackedVector2Array(
		[
			at + Vector2(-size * 0.5 - 2, -r * 0.1),
			at + Vector2(size * 0.5 + 2, -r * 0.1),
			at + Vector2(0, size * 0.62)
		]
	)
	canvas.draw_colored_polygon(tri, Palette.INK)
	canvas.draw_circle(at + Vector2(-r, -r * 0.4), r, color)
	canvas.draw_circle(at + Vector2(r, -r * 0.4), r, color)
	canvas.draw_colored_polygon(
		PackedVector2Array(
			[
				at + Vector2(-size * 0.5 + 1, -r * 0.1),
				at + Vector2(size * 0.5 - 1, -r * 0.1),
				at + Vector2(0, size * 0.5)
			]
		),
		color
	)
