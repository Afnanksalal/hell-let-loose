class_name HllHouseArt
extends RefCounted
## Loads and draws the generated PNG art of the house, the stages and the interface. An art
## path names the PNG (`.../sofa.png`); the old `.svg` spelling of the same id still works.
## Environment PNGs are painted at PNG_RES times their layout size and used as they are. UI
## PNGs are resampled to their layout size (`assets/ui/sizes.json`) times `art_scale`, so
## nine-slice margins and layouts keep their numbers.

const HOUSE_DIR: String = "res://assets/environments/house/"
const CHAR_DIR: String = "res://assets/characters/"
const SIZES_PATH: String = "res://assets/ui/sizes.json"
## Every prop keeps its ground shadow this many pixels above its bottom edge.
const FOOT: float = 10.0
## Textures are made at this multiple of their on-screen size, so they stay crisp at 1080p.
const RES: float = 2.0
## Environment PNGs are painted at this multiple of the size they are laid out at.
const PNG_RES: float = 2.0

static var _cache: Dictionary = {}
static var _natural: Dictionary = {}
static var _sizes: Dictionary = {}


## The texture of an art path at `art_scale`, or null when no PNG ships for it.
static func texture(path: String, art_scale: float = 1.0) -> Texture2D:
	var key: String = "%s@%.3f" % [path, art_scale]
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D = _png_texture(path, art_scale)
	if tex != null:
		_cache[key] = tex
	return tex


## The PNG an art path names (the path itself, or its `.svg` spelling turned into `.png`), or ""
## when none ships.
static func png_sibling(path: String) -> String:
	var png: String = path.get_basename() + ".png"
	if FileAccess.file_exists(png) or ResourceLoader.exists(png):
		return png
	return ""


static func _png_texture(path: String, art_scale: float) -> Texture2D:
	var png: String = png_sibling(path)
	if png == "":
		return null
	# The imported texture is the shipped one; the raw file only stands in before an import.
	var imported: Texture2D = load(png) as Texture2D if ResourceLoader.exists(png) else null
	var layout: Vector2 = layout_size(path)
	if imported != null and layout == Vector2.ZERO:
		_natural[path] = imported.get_size() / PNG_RES
		return imported
	var img: Image = imported.get_image() if imported != null else null
	if (img == null or img.is_empty()) and FileAccess.file_exists(png):
		img = Image.load_from_file(png)
	if img == null or img.is_empty():
		return null
	if layout == Vector2.ZERO:
		_natural[path] = img.get_size() / PNG_RES
		return ImageTexture.create_from_image(img)
	_natural[path] = layout
	var target := Vector2i((layout * art_scale * RES).round())
	if target.x > 0 and target.y > 0 and Vector2i(img.get_size()) != target:
		img.decompress()
		img.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)


## The layout size of a UI image (`assets/ui/sizes.json`), or zero for art that is laid out at
## its PNG size over PNG_RES (environments, stages).
static func layout_size(path: String) -> Vector2:
	if _sizes.is_empty():
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SIZES_PATH))
		if raw is Dictionary and (raw as Dictionary).get("sizes") is Dictionary:
			_sizes = raw["sizes"]
	var id: String = path.get_basename().trim_prefix("res://assets/")
	var size: Variant = _sizes.get(id)
	if size is Array and (size as Array).size() == 2:
		return Vector2(float(size[0]), float(size[1]))
	return Vector2.ZERO


## Whether a PNG ships for an art path.
static func has_art(path: String) -> bool:
	return png_sibling(path) != ""


## Layout size in pixels of an art path at scale 1.
static func natural(path: String) -> Vector2:
	if not _natural.has(path):
		texture(path, 1.0)
	return _natural.get(path, Vector2.ZERO)


## The `_night` variant of a prop when one exists and it is bedtime.
static func variant(art: StringName, night: bool) -> StringName:
	var alt := StringName(String(art) + "_night")
	if night and has_art(HOUSE_DIR + String(alt) + ".png"):
		return alt
	return art


static func prop(art: StringName, art_scale: float = 1.0) -> Texture2D:
	return texture(HOUSE_DIR + String(art) + ".png", art_scale)


static func character(art: StringName, art_scale: float = 1.0) -> Texture2D:
	return texture(CHAR_DIR + String(art) + ".png", art_scale)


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
	var size: Vector2 = natural(HOUSE_DIR + String(art) + ".png") * art_scale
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
	_sizes.clear()
