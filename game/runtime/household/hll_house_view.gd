class_name HllHouseView
extends Node2D
## Paints the house from the room SVGs (one per room, day and bedtime), then
## rugs, wall props and a light vignette. Day is warm, bedtime is cool.

const ROOM_DIR: String = "res://assets/environments/"

var night: bool = false


func _draw() -> void:
	var tag: String = "night" if night else "day"
	draw_rect(HllHouseLayout.WORLD.grow(60.0), Palette.INK)
	_room("room_nursery_%s" % tag, Rect2(0, 0, 960, 540))
	_room("room_hallway_%s" % tag, HllHouseLayout.HALLWAY)
	_room("room_kitchen_%s" % tag, Rect2(1920, 0, 960, 540))
	# The rooms off the hallway use the hallway's floor until they get art of their own.
	for side: Rect2 in [HllHouseLayout.CLOSET, HllHouseLayout.BATHROOM, HllHouseLayout.BEDROOM]:
		_room("room_hallway_%s" % tag, side)
	# Side walls and low edges.
	for wall: Rect2 in HllHouseLayout.WALLS:
		if wall.position.y >= 400.0 or wall.position.x < 0.0 or wall.position.x >= 2880.0:
			draw_rect(wall, Palette.INK)
	_rugs()
	_wall_props()


## Draws the top-left part of a 960 x 540 room that fits `area`.
func _room(art: String, area: Rect2) -> void:
	var tex: Texture2D = HllHouseArt.texture(ROOM_DIR + art + ".svg", 1.0)
	var k: float = tex.get_width() / 960.0
	draw_texture_rect_region(tex, area, Rect2(Vector2.ZERO, area.size * k))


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
