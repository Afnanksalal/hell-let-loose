class_name HllRoomFore
extends RefCounted
## Where the foreground occluders of a room are drawn (A4, D330). A fore layer is a full-frame
## plate of framing objects (curtains, a toy at the edge). Drawn over the whole room it hides
## the room, so each object is drawn on its own, shrunk by the room's scale and kept at the
## same relative place in the room's free space. The objects and scales are data:
## `assets/environments/rooms/fore_layout.json`, written by `tools/genai/env_fore_layout.py`:
##   {"<room>": {"scale": 0.5, "day": [[x, y, w, h], ...], "night": [...]}}
## with each rectangle normalized to the layer.

const PATH: String = "res://assets/environments/rooms/fore_layout.json"

static var _data: Dictionary = {}
static var _loaded: bool = false


## The whole layout: room -> {scale, day, night}.
static func layout() -> Dictionary:
	if not _loaded:
		_loaded = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary:
			_data = parsed
	return _data


## The scale objects of `room` are drawn at, or 0 for a room with no layout.
static func scale_of(room: StringName) -> float:
	return float(layout().get(String(room), {}).get("scale", 0.0))


## The source rectangles (normalized to the layer) of the objects of a room's layer.
static func sources(room: StringName, night: bool) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var rows: Variant = layout().get(String(room), {}).get("night" if night else "day", [])
	for row: Variant in rows:
		var r := row as Array
		out.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
	return out


## The rectangle in the room (`area`, world pixels) an object with source `src` is drawn in.
static func destination(room: StringName, src: Rect2, area: Rect2) -> Rect2:
	var size := src.size * area.size * scale_of(room)
	var free := area.size - size
	var fx := src.position.x / maxf(1.0 - src.size.x, 0.001)
	var fy := src.position.y / maxf(1.0 - src.size.y, 0.001)
	return Rect2(
		area.position + Vector2(clampf(fx, 0.0, 1.0) * free.x, clampf(fy, 0.0, 1.0) * free.y), size
	)


## Paints the objects of a room's fore layer on `canvas`. `texture` is the layer's PNG.
static func paint(
	canvas: CanvasItem, room: StringName, night: bool, area: Rect2, texture: Texture2D
) -> void:
	var px := texture.get_size()
	for src: Rect2 in sources(room, night):
		canvas.draw_texture_rect_region(
			texture, destination(room, src, area), Rect2(src.position * px, src.size * px)
		)


static func release() -> void:
	_data.clear()
	_loaded = false
