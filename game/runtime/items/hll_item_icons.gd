class_name HllItemIcons
extends RefCounted
## Finds the icon of an item part (D250). A part's `icon` field wins; without one the icon is
## `assets/ui/items/<folder>/<id>.png`. A missing file gives a null texture, never an error.

const DIR: String = "res://assets/ui/"

## Item part script class -> folder under assets/ui/items.
const FOLDERS: Dictionary = {
	&"HllGearBase": "gear",
	&"HllSkillDef": "skills",
	&"HllCosmeticDef": "cosmetics",
	&"HllIngredient": "ingredients",
	&"HllRarity": "rarities",
}

static var _cache: Dictionary = {}


## The res:// path of the icon for `part`, or "" when the part has none on disk.
static func path_for(part: HllItemPart) -> String:
	if part == null:
		return ""
	var rel: String = part.icon
	if rel.is_empty():
		var folder: String = FOLDERS.get(StringName(part.get_script().get_global_name()), "")
		if folder.is_empty():
			return ""
		rel = "items/%s/%s" % [folder, part.id]
	var path: String = "%s%s.png" % [DIR, rel]
	return path if ResourceLoader.exists(path) or FileAccess.file_exists(path) else ""


## The icon texture for `part`, or null.
static func texture_for(part: HllItemPart) -> Texture2D:
	return texture_at(path_for(part))


## Loads a PNG icon by path with a cache. Reads the raw file first, so it also works before import.
static func texture_at(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null and FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_cache[path] = tex
	return tex


## The icon of a generated item: the icon of the base part it was built from.
static func texture_for_item(item: HllGeneratedItem) -> Texture2D:
	if item == null:
		return null
	return texture_for(HllItemCatalog.shared().item_part(item.kind, item.base))


## A square TextureRect showing the icon of `part` (empty when it has none).
static func rect(part: HllItemPart, px: float = 64.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = texture_for(part)
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_cache.clear()
