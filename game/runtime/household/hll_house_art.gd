class_name HllHouseArt
extends RefCounted
## Loads and draws the house SVG art. SVGs are rasterised at the size they
## are drawn, so the small characters stay crisp. Falls back to the imported
## texture when the raw file is not shipped (exported builds).

const HOUSE_DIR: String = "res://assets/environments/house/"
const CHAR_DIR: String = "res://assets/characters/"
## Every prop SVG keeps its ground shadow this many pixels above its bottom edge.
const FOOT: float = 10.0
## Textures are rasterised at this multiple of their on-screen size, so they stay crisp at 1080p.
const RES: float = 2.0
## Environment PNGs are painted at this multiple of the size they are laid out at.
const PNG_RES: float = 2.0

static var _cache: Dictionary = {}
static var _natural: Dictionary = {}


## A texture for an art path. A PNG of the same id always wins over an SVG; the SVG is
## rasterised at `art_scale` only when no PNG ships.
static func texture(path: String, art_scale: float = 1.0) -> Texture2D:
	var key: String = "%s@%.3f" % [path, art_scale]
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D = _png_texture(path, art_scale)
	if tex == null and path.ends_with(".svg") and FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_svg_from_string(FileAccess.get_file_as_string(path), art_scale * RES) == OK:
			tex = ImageTexture.create_from_image(img)
			_natural[path] = img.get_size() / (art_scale * RES)
	if tex == null:
		tex = load(path) as Texture2D if ResourceLoader.exists(path) else null
		if tex == null:
			return null
		var imported_2x: bool = path.contains("/environments/") or path.contains("/characters/")
		_natural[path] = tex.get_size() / (2.0 if imported_2x else 1.0)
	_cache[key] = tex
	return tex


## The PNG sibling of an `.svg` path (the generated art wins over the SVG), or "" when none.
static func png_sibling(path: String) -> String:
	if not path.ends_with(".svg"):
		return ""
	var png: String = path.trim_suffix(".svg") + ".png"
	if FileAccess.file_exists(png) or ResourceLoader.exists(png):
		return png
	return ""


## The PNG for `path`. Environment art is painted at PNG_RES times its layout size and is used
## as is; other art (UI, items) is resampled to the size its SVG was drawn at, when one exists.
static func _png_texture(path: String, art_scale: float) -> Texture2D:
	var png: String = png_sibling(path)
	if png == "":
		return null
	# The imported texture is the shipped one; the raw file only stands in before an import.
	var imported: Texture2D = load(png) as Texture2D if ResourceLoader.exists(png) else null
	if imported != null and path.contains("/environments/"):
		_natural[path] = imported.get_size() / PNG_RES
		return imported
	var img: Image = imported.get_image() if imported != null else null
	if (img == null or img.is_empty()) and FileAccess.file_exists(png):
		img = Image.load_from_file(png)
	if img == null or img.is_empty():
		return null
	if path.contains("/environments/"):
		_natural[path] = img.get_size() / PNG_RES
		return ImageTexture.create_from_image(img)
	var nat: Vector2 = _svg_size(path)
	if nat == Vector2.ZERO:
		nat = img.get_size()
	_natural[path] = nat
	var target := Vector2i((nat * art_scale * RES).round())
	if target.x > 0 and target.y > 0 and Vector2i(img.get_size()) != target:
		img.decompress()
		img.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)


## Width and height an SVG declares, or zero when it cannot be read.
static func _svg_size(path: String) -> Vector2:
	if FileAccess.file_exists(path):
		var head: String = FileAccess.get_file_as_string(path).left(400)
		var re := RegEx.create_from_string('width="([0-9.]+)"\\s+height="([0-9.]+)"')
		var m := re.search(head)
		if m != null:
			return Vector2(m.get_string(1).to_float(), m.get_string(2).to_float())
	return Vector2.ZERO


## Whether an art file (a PNG, or the SVG it replaces) ships for `path`.
static func has_art(path: String) -> bool:
	return png_sibling(path) != "" or FileAccess.file_exists(path) or ResourceLoader.exists(path)


## Unscaled size in pixels of an SVG already loaded with `texture`.
static func natural(path: String) -> Vector2:
	if not _natural.has(path):
		texture(path, 1.0)
	return _natural[path]


## The `_night` variant of a prop when one exists and it is bedtime.
static func variant(art: StringName, night: bool) -> StringName:
	var alt := StringName(String(art) + "_night")
	if night and has_art(HOUSE_DIR + String(alt) + ".svg"):
		return alt
	return art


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
	var tex: Texture2D = prop(art, art_scale)
	var size: Vector2 = natural(HOUSE_DIR + String(art) + ".svg") * art_scale
	var top_left: Vector2 = at - size * 0.5
	if not centered:
		top_left = at - Vector2(size.x * 0.5, size.y - FOOT * art_scale)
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


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_cache.clear()
	_natural.clear()
