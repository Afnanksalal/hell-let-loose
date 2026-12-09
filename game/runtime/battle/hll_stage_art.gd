class_name HllStageArt
extends RefCounted
## The layered night stage of a battle (A4, D301): a back plate, a separate floor layer and two
## or three set pieces that animate on twos (12 fps). Each stage is a folder
## `assets/environments/night/<stage id>/` with a `stage.json`:
##   {"back": "back", "floor": "floor", "pieces": [{"id", "anim", "pos": [x, y], "width"}]}
## Files are named by id (PNG, drawn through HllHouseArt like every other art id). Positions are
## in the 960 x 540 battle picture, `pos` is the pivot of the piece and `width` its drawn width.

const DIR: String = "res://assets/environments/night/"
## Animation frame rate: stepped, like the rest of the art.
const FPS: float = 12.0
const ANIMS: Array[StringName] = [
	&"sway", &"wobble", &"flicker", &"pulse", &"drift", &"bob", &"rock"
]

static var _cache: Dictionary = {}


## The layers of a stage, or {} when the stage has none.
static func layers(stage_id: StringName) -> Dictionary:
	if _cache.has(stage_id):
		return _cache[stage_id]
	var out: Dictionary = {}
	var json_path: String = "%s%s/stage.json" % [DIR, stage_id]
	if FileAccess.file_exists(json_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		if parsed is Dictionary:
			out = parsed
	_cache[stage_id] = out
	return out


static func has_stage(stage_id: StringName) -> bool:
	return not layers(stage_id).is_empty()


## Problems with a stage's data and files, for the smoke test. Empty when it is sound.
static func problems(stage_id: StringName) -> Array[String]:
	var out: Array[String] = []
	var data := layers(stage_id)
	if data.is_empty():
		out.append("%s: no stage.json" % stage_id)
		return out
	for key: String in ["back", "floor"]:
		if not HllHouseArt.has_art(_path(stage_id, str(data.get(key, "")))):
			out.append("%s: missing %s layer" % [stage_id, key])
	var pieces: Array = data.get("pieces", [])
	if pieces.size() < 2 or pieces.size() > 3:
		out.append("%s: needs 2 or 3 set pieces, has %d" % [stage_id, pieces.size()])
	for piece: Dictionary in pieces:
		if not HllHouseArt.has_art(_path(stage_id, str(piece.get("id", "")))):
			out.append("%s: missing piece %s" % [stage_id, piece.get("id", "")])
		if not ANIMS.has(StringName(str(piece.get("anim", "")))):
			out.append("%s: unknown anim %s" % [stage_id, piece.get("anim", "")])
	return out


static func _path(stage_id: StringName, id: String) -> String:
	return "%s%s/%s.svg" % [DIR, stage_id, id]


## Draws the stage on `canvas` at `time` seconds. `pulse` (0 to 1) brightens the floor on a beat.
static func draw(
	canvas: CanvasItem, stage_id: StringName, size: Vector2, time: float, pulse: float = 0.0
) -> bool:
	var data := layers(stage_id)
	if data.is_empty():
		return false
	canvas.draw_texture_rect(
		HllHouseArt.texture(_path(stage_id, data["back"]), 1.0), Rect2(Vector2.ZERO, size), false
	)
	canvas.draw_texture_rect(
		HllHouseArt.texture(_path(stage_id, data["floor"]), 1.0),
		Rect2(Vector2.ZERO, size),
		false,
		Color(1.0 + 0.12 * pulse, 1.0 + 0.12 * pulse, 1.0 + 0.12 * pulse)
	)
	var step: float = floorf(time * FPS) / FPS
	for piece: Dictionary in data.get("pieces", []):
		_draw_piece(canvas, stage_id, piece, step)
	return true


static func _draw_piece(
	canvas: CanvasItem, stage_id: StringName, piece: Dictionary, t: float
) -> void:
	var path := _path(stage_id, str(piece["id"]))
	var tex: Texture2D = HllHouseArt.texture(path, 1.0)
	var w: float = float(piece.get("width", 200.0))
	var dim := Vector2(w, w * tex.get_height() / float(tex.get_width()))
	var at := Vector2(float(piece["pos"][0]), float(piece["pos"][1]))
	var seed_off: float = float(hash(piece["id"]) % 97) * 0.1
	var rot: float = 0.0
	var scl := Vector2.ONE
	var shift := Vector2.ZERO
	var alpha: float = 1.0
	var pivot := Vector2(dim.x * 0.5, dim.y * 0.5)
	match StringName(str(piece.get("anim", "sway"))):
		&"sway":
			rot = deg_to_rad(3.5) * sin(t * 1.6 + seed_off)
			pivot = Vector2(dim.x * 0.5, 0.0)
		&"wobble":
			rot = deg_to_rad(2.0) * sin(t * 2.4 + seed_off)
			scl = Vector2(1.0 + 0.015 * sin(t * 4.8), 1.0 - 0.015 * sin(t * 4.8))
			pivot = Vector2(dim.x * 0.5, dim.y)
		&"rock":
			rot = deg_to_rad(6.0) * sin(t * 2.0 + seed_off)
			pivot = Vector2(dim.x * 0.5, dim.y)
		&"flicker":
			alpha = 0.55 + 0.45 * absf(sin(t * 9.0 + seed_off)) * (0.6 + 0.4 * sin(t * 2.3))
		&"pulse":
			var s: float = 1.0 + 0.035 * sin(t * 2.6 + seed_off)
			scl = Vector2(s, s)
		&"drift":
			shift = Vector2(18.0 * sin(t * 0.7 + seed_off), 7.0 * sin(t * 1.4 + seed_off))
		&"bob":
			shift = Vector2(0.0, 8.0 * sin(t * 1.8 + seed_off))
	canvas.draw_set_transform(at + shift, rot, scl)
	canvas.draw_texture_rect(tex, Rect2(-pivot, dim), false, Color(1, 1, 1, alpha))
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_cache.clear()
