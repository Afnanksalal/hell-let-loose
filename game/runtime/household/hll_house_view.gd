class_name HllHouseView
extends Node2D
## Paints the house from the room art (day and bedtime), in layers for depth: the back plate
## of each room, a floor "mid" layer of light patches and scuffs, then rugs and wall props.
## A "fore" layer of occluders (curtain edges, a toy at the frame edge) is painted by a child
## node above the actors. Day is warm, bedtime is cool. Art ids are PNG paths; HllHouseArt
## draws the PNG of the same id (A4, D300).

const ROOM_DIR: String = "res://assets/environments/"
const LAYER_DIR: String = "res://assets/environments/rooms/"
const FORE_Z: int = 60
## Room -> the rectangle its art covers, in world pixels. The hallway art is a 960 x 274 strip.
const AREAS: Dictionary = {
	&"nursery": Rect2(0, 0, 960, 540),
	&"hallway": Rect2(960, 126, 960, 274),
	&"kitchen": Rect2(1920, 0, 960, 540),
}

var night: bool = false

var _fore: HllDrawProxy


func _ready() -> void:
	_fore = HllDrawProxy.new()
	_fore.z_as_relative = false
	_fore.z_index = FORE_Z
	_fore.painter = _paint_fore
	add_child(_fore)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW and _fore != null:
		_fore.queue_redraw()


func _draw() -> void:
	var tag: String = "night" if night else "day"
	draw_rect(HllHouseLayout.WORLD.grow(60.0), Palette.INK)
	_room("room_nursery_%s" % tag, AREAS[&"nursery"])
	_room("room_hallway_%s" % tag, AREAS[&"hallway"])
	_room("room_kitchen_%s" % tag, AREAS[&"kitchen"])
	for room: StringName in AREAS:
		_layer(self, room, "mid")
	for room in HllRoomArt.ROOMS:
		HllRoomArt.draw_floor(self, room, night)
		_layer(self, room, "mid")
	# Side walls and low edges.
	for wall: Rect2 in HllHouseLayout.WALLS:
		if wall.position.y >= 400.0 or wall.position.x < 0.0 or wall.position.x >= 2880.0:
			draw_rect(wall, Palette.INK)
	_rugs()
	_wall_props()


## Draws the top-left part of a 960 x 540 room that fits `area`.
func _room(art: String, area: Rect2) -> void:
	var tex: Texture2D = HllHouseArt.texture(ROOM_DIR + art + ".png", 1.0)
	var k: float = tex.get_width() / 960.0
	draw_texture_rect_region(tex, area, Rect2(Vector2.ZERO, area.size * k))


## The rectangle a room's layers cover.
func _area_of(room: StringName) -> Rect2:
	if AREAS.has(room):
		return AREAS[room]
	return HllRoomArt.rect_of(room)


## Paints one transparent layer ("mid" or "fore") of a room over its whole area, when the
## room has that layer.
func _layer(canvas: CanvasItem, room: StringName, layer: String) -> void:
	var id: String = "%s%s/%s_%s.png" % [LAYER_DIR, room, "night" if night else "day", layer]
	if not HllHouseArt.has_art(id):
		return
	canvas.draw_texture_rect(HllHouseArt.texture(id, 1.0), _area_of(room), false)


func _paint_fore(canvas: CanvasItem) -> void:
	for room: StringName in AREAS:
		_paint_room_fore(canvas, room)
	for room in HllRoomArt.ROOMS:
		_paint_room_fore(canvas, room)


## Paints the occluders of a room: each object on its own, sized and placed for the room.
func _paint_room_fore(canvas: CanvasItem, room: StringName) -> void:
	var id: String = "%s%s/%s_fore.png" % [LAYER_DIR, room, "night" if night else "day"]
	if not HllHouseArt.has_art(id):
		return
	HllRoomFore.paint(canvas, room, night, _area_of(room), HllHouseArt.texture(id, 1.0))


func _rugs() -> void:
	HllHouseArt.draw_prop(
		self, &"rug_round", HllHouseLayout.RUG_ROUND + Vector2(0, 8), 0.85, false, false
	)
	HllHouseArt.draw_prop(
		self, &"rug_runner", HllHouseLayout.RUG_RUNNER + Vector2(0, 5), 0.94, false, false
	)
	HllHouseArt.draw_prop(
		self, &"rug_round", HllHouseLayout.RUG_KITCHEN + Vector2(0, 8), 0.95, false, false
	)


func _wall_props() -> void:
	var window_art: StringName = &"window_night" if night else &"window_day"
	for pos: Vector2 in HllHouseLayout.WINDOWS:
		HllHouseArt.draw_prop(self, window_art, pos, 1.0, false, true)
	for pos: Vector2 in HllHouseLayout.FRAMES:
		HllHouseArt.draw_prop(self, &"frame", pos, 0.9, false, true)
	HllHouseArt.draw_prop(self, &"door", HllHouseLayout.FRONT_DOOR, 1.0, false, true)
	HllHouseArt.draw_prop(self, &"wall_clock", HllHouseLayout.CLOCK, 0.9, false, true)
