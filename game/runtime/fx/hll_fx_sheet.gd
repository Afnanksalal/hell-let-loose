class_name HllFxSheet
extends RefCounted
## One pixel effect: a sprite sheet plus its fx.json (assets/fx/<id>/). Frames are laid
## out left to right, top to bottom, `columns` per row, each `frame_size` pixels. Loaded
## once per id and shared by every player (HllFx.play).

const FX_DIR := "res://assets/fx/"
const BLENDS: Array[String] = ["normal", "add"]
const FPS_ALLOWED: Array[int] = [12, 24]
const GRID := 4

var id: StringName = &""
var texture: Texture2D = null
var frame_size: Vector2i = Vector2i.ZERO
var frames: int = 0
var columns: int = 1
var fps: int = 12
var loop: bool = false
## The pixel of a frame that sits on the player's position.
var anchor: Vector2 = Vector2.ZERO
var blend: String = "normal"


## Seconds one pass of the effect lasts.
func duration() -> float:
	return float(frames) / float(fps)


## The frame shown `elapsed` seconds after the start: frames hold (stepped), a loop wraps
## and a one-shot stays on its last frame. -1 once a one-shot has ended.
func frame_at(elapsed: float) -> int:
	var index := int(floor(maxf(0.0, elapsed) * fps + 0.0001))
	if loop:
		return index % frames
	return index if index < frames else -1


## The texture region of frame `index`.
func region(index: int) -> Rect2:
	var col := index % columns
	var row := floori(float(index) / float(columns))
	return Rect2(Vector2(col * frame_size.x, row * frame_size.y), Vector2(frame_size))


## The problems with an fx.json body for a sheet of `sheet_size` pixels; empty when fine.
static func validate(data: Dictionary, sheet_size: Vector2i) -> PackedStringArray:
	var problems := PackedStringArray()
	for key: String in ["id", "frame_size", "frames", "columns", "fps", "anchor", "blend"]:
		if not data.has(key):
			problems.append("missing %s" % key)
	if not problems.is_empty():
		return problems
	var fs: Variant = data["frame_size"]
	if not (fs is Array and (fs as Array).size() == 2):
		problems.append("frame_size must be [w, h]")
		return problems
	var w := int(fs[0])
	var h := int(fs[1])
	if w <= 0 or h <= 0:
		problems.append("frame_size must be positive")
		return problems
	if w % GRID != 0 or h % GRID != 0:
		problems.append("frame_size %dx%d is off the %d px grid" % [w, h, GRID])
	var count := int(data["frames"])
	var cols := int(data["columns"])
	if count < 2:
		problems.append("an effect needs at least 2 frames")
	if cols < 1 or cols > maxi(1, count):
		problems.append("columns %d out of range" % cols)
	else:
		var rows := ceili(float(count) / float(cols))
		if sheet_size != Vector2i(cols * w, rows * h):
			problems.append(
				"sheet is %s, expected %s" % [sheet_size, Vector2i(cols * w, rows * h)]
			)
	if not int(data["fps"]) in FPS_ALLOWED:
		problems.append("fps %s is not 12 or 24" % data["fps"])
	if not String(data["blend"]) in BLENDS:
		problems.append("blend %s is not normal or add" % data["blend"])
	var anchor_v: Variant = data["anchor"]
	if not (anchor_v is Array and (anchor_v as Array).size() == 2):
		problems.append("anchor must be [x, y]")
	else:
		var ax := float(anchor_v[0])
		var ay := float(anchor_v[1])
		if ax < 0.0 or ay < 0.0 or ax > w or ay > h:
			problems.append("anchor (%s, %s) is outside the frame" % [ax, ay])
	return problems


## Loads assets/fx/<fx_id>/; null (with the reason in `problems`) when it is missing or bad.
static func open(fx_id: StringName, problems: PackedStringArray = PackedStringArray()) -> HllFxSheet:
	var dir := FX_DIR + String(fx_id) + "/"
	var json_path := dir + "fx.json"
	if not FileAccess.file_exists(json_path):
		problems.append("no %s" % json_path)
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not parsed is Dictionary:
		problems.append("%s is not a JSON object" % json_path)
		return null
	var data: Dictionary = parsed
	if String(data.get("id", "")) != String(fx_id):
		problems.append("%s names id %s" % [json_path, data.get("id", "")])
		return null
	var tex := _texture(dir + String(data.get("sheet", "sheet.png")))
	if tex == null:
		problems.append("no sheet for %s" % fx_id)
		return null
	var found := validate(data, Vector2i(tex.get_size()))
	if not found.is_empty():
		problems.append_array(found)
		return null
	var sheet := HllFxSheet.new()
	sheet.id = fx_id
	sheet.texture = tex
	sheet.frame_size = Vector2i(int(data["frame_size"][0]), int(data["frame_size"][1]))
	sheet.frames = int(data["frames"])
	sheet.columns = int(data["columns"])
	sheet.fps = int(data["fps"])
	sheet.loop = bool(data.get("loop", false))
	sheet.anchor = Vector2(float(data["anchor"][0]), float(data["anchor"][1]))
	sheet.blend = String(data["blend"])
	return sheet


## The raw PNG when it ships (editor, tests), else the imported texture (exports).
static func _texture(path: String) -> Texture2D:
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			return ImageTexture.create_from_image(img)
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null
