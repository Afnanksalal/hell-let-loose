class_name HllRigLibrary
extends RefCounted
## Finds, loads and caches rigs and their textures.
##
## A character's rig is `assets/characters/<char_id>/rig.json`. A customizable baby of an
## age stage uses the shared base rig `assets/characters/base_<age>/rig.json`, and the
## identity swap sets `assets/characters/baby_parts/<age>/<rig_slot>/<part_id>.png` are
## merged into that rig's swap slots as extra frames (frame id = part id), so any outfit,
## hat or hair drawn for an age fits every baby of that age.
##
## `shipped_problems` is part of the smoke test: a shipped rig that does not pass the
## validator stops the game from saying it is ready.

const CHAR_DIR: String = "res://assets/characters"
const PARTS_DIR: String = "res://assets/characters/baby_parts"
const AGES: Array[StringName] = [&"baby", &"toddler", &"kid", &"teen", &"adult"]
## Where a rig's root bone (the feet) stands in the legacy 256 px character canvas,
## measured down from its centre. The old baby art has its feet there (HllBaby.FEET_Y
## 236 from the top), so a rig drops into any place the old art was drawn.
const CANVAS_FEET_Y: float = 108.0

static var _rigs: Dictionary = {}
static var _textures: Dictionary = {}
static var _sizes: Dictionary = {}


## The rig of a character folder, checked, or null when it has none or it is invalid.
## Invalid rigs log their problems once and the caller falls back to the old art.
static func rig(char_id: StringName, root: String = CHAR_DIR) -> HllRigData:
	return _cached(root.path_join(String(char_id)), {})


## The base rig of an age stage with that age's identity swap sets merged in.
static func base_rig(
	age: StringName, root: String = CHAR_DIR, parts_root: String = PARTS_DIR
) -> HllRigData:
	var dir := root.path_join("base_%s" % age)
	return _cached(dir, swap_sets(parts_root.path_join(String(age))))


## Loads `<dir>/rig.json` without the cache and without dropping invalid rigs.
static func check_dir(dir: String, extra: Dictionary = {}) -> HllRigData:
	return HllRigData.load_file(dir.path_join("rig.json"), extra)


## slot -> {part_id: path} for every PNG under `<age_dir>/<slot>/`.
static func swap_sets(age_dir: String) -> Dictionary:
	var out: Dictionary = {}
	var d := DirAccess.open(age_dir)
	if d == null:
		return out
	for slot in d.get_directories():
		var frames: Dictionary = {}
		for f in DirAccess.get_files_at(age_dir.path_join(slot)):
			var file := f.trim_suffix(".import").trim_suffix(".remap")
			if file.get_extension().to_lower() == "png":
				frames[StringName(file.get_basename())] = age_dir.path_join(slot).path_join(file)
		if not frames.is_empty():
			out[StringName(slot)] = frames
	return out


static func clear_cache() -> void:
	_rigs.clear()
	_textures.clear()
	_sizes.clear()


static func _cached(dir: String, extra: Dictionary) -> HllRigData:
	if _rigs.has(dir):
		return _rigs[dir]
	var path := dir.path_join("rig.json")
	var data: HllRigData = null
	if FileAccess.file_exists(path):
		data = HllRigData.load_file(path, extra)
		if not data.ok():
			push_warning("Rig not used: %s" % "; ".join(data.problems))
			data = null
	_rigs[dir] = data
	return data


## Every folder under `root` (recursively) that holds a rig.json.
static func rig_dirs(root: String = CHAR_DIR) -> PackedStringArray:
	var out := PackedStringArray()
	_collect(root, out, 0)
	out.sort()
	return out


static func _collect(dir: String, out: PackedStringArray, depth: int) -> void:
	if depth > 6:
		return
	if FileAccess.file_exists(dir.path_join("rig.json")):
		out.append(dir)
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out, depth + 1)


## Problems with every shipped rig. Base rigs are checked with their swap sets. Rigs
## that set `"strict": true` also fail on contract gaps (missing required anims, etc.).
static func shipped_problems(
	root: String = CHAR_DIR, parts_root: String = PARTS_DIR
) -> Array[String]:
	var out: Array[String] = []
	for dir in rig_dirs(root):
		var extra: Dictionary = {}
		var name := dir.get_file()
		if name.begins_with("base_"):
			extra = swap_sets(parts_root.path_join(name.trim_prefix("base_")))
		var data := check_dir(dir, extra)
		out.append_array(data.problems)
		var raw: Variant = JSON.parse_string(
			FileAccess.get_file_as_string(dir.path_join("rig.json"))
		)
		if raw is Dictionary and bool((raw as Dictionary).get("strict", false)):
			for gap in data.gaps:
				out.append("%s: %s" % [dir.path_join("rig.json"), gap])
	# A swap set with no base rig to align to cannot be drawn.
	var parts := DirAccess.open(parts_root)
	if parts != null:
		for age in parts.get_directories():
			if not FileAccess.file_exists(root.path_join("base_%s" % age).path_join("rig.json")):
				out.append("%s/%s: swap sets but no base rig base_%s" % [parts_root, age, age])
	return out


## A texture for a PNG: the imported resource when there is one, else read from disk
## (tests and freshly generated art before the editor imported it).
static func texture(path: String) -> Texture2D:
	if _textures.has(path):
		return _textures[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_textures[path] = tex
	return tex


## Pixel size of a PNG, or zero when it cannot be read.
static func image_size(path: String) -> Vector2i:
	if _sizes.has(path):
		return _sizes[path]
	var size := Vector2i.ZERO
	var bytes := FileAccess.get_file_as_bytes(path)
	# PNG: 8-byte signature, then the IHDR chunk with width and height big-endian.
	if bytes.size() >= 24 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		var w := (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19]
		var h := (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23]
		size = Vector2i(w, h)
	_sizes[path] = size
	return size


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	clear_cache()
	HllMinionRig.clear_cache()
