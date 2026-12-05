class_name HllHouseView
extends Node2D
## Paints the floor plan from Palette colors. Day is warm, bedtime is cool.

var night: bool = false


func _draw() -> void:
	var floor_col: Color = Palette.NIGHT_FLOOR if night else Palette.DAY_FLOOR
	var wall_col: Color = Palette.NIGHT_WALL if night else Palette.DAY_WALL
	var plank: Color = floor_col.darkened(0.12)
	var rooms: Array[Rect2] = [
		HllHouseLayout.NURSERY, HllHouseLayout.HALLWAY, HllHouseLayout.KITCHEN
	]
	draw_rect(HllHouseLayout.WORLD.grow(60.0), Palette.INK)
	for room: Rect2 in rooms:
		draw_rect(room, floor_col)
		var y: float = room.position.y
		var i: int = 0
		while y < room.end.y:
			if i % 2 == 0:
				draw_rect(Rect2(room.position.x, y, room.size.x, 30.0), plank)
			y += 30.0
			i += 1
	# Room tints so each space reads at a glance.
	draw_rect(Rect2(40, 120, 280, 260), Color(Palette.ONESIE[0], 0.18))
	draw_rect(Rect2(2000, 230, 560, 220), Color(Palette.ONESIE[4], 0.16))
	draw_rect(Rect2(1010, 280, 860, 70), Color(Palette.DAY_ACCENT, 0.18))
	# Back walls.
	draw_rect(Rect2(0, 0, 960, HllHouseLayout.BACK_WALL), wall_col)
	draw_rect(Rect2(1920, 0, 960, HllHouseLayout.BACK_WALL), wall_col)
	draw_rect(Rect2(960, 126, 960, HllHouseLayout.HALL_BACK_WALL), wall_col)
	for x in range(0, 2880, 120):
		var top: float = 0.0 if x < 960 or x >= 1920 else 126.0
		draw_rect(Rect2(x + 52, top + 8, 16, 8), Color(Palette.INK, 0.12))
	# Side walls and wall edges.
	for wall: Rect2 in HllHouseLayout.WALLS:
		var edge: Rect2 = wall.intersection(HllHouseLayout.WORLD.grow(30.0))
		if edge.size.x > 0.0 and edge.size.y > 0.0:
			draw_rect(edge, wall_col.darkened(0.25))
	for wall: Rect2 in HllHouseLayout.WALLS:
		draw_rect(wall, Palette.INK, false, Palette.OUTLINE_PX)
	# Rugs.
	draw_circle(Vector2(520, 330), 110.0, Palette.INK)
	draw_circle(Vector2(520, 330), 104.0, Palette.DAY_ACCENT.darkened(0.1 if night else 0.0))
	draw_circle(Vector2(520, 330), 62.0, Palette.UI_HIGHLIGHT.darkened(0.2 if night else 0.0))
	draw_rect(Rect2(1180, 296, 640, 48), Palette.INK)
	draw_rect(Rect2(1184, 300, 632, 40), Palette.ONESIE[2].darkened(0.1 if night else 0.0))
	# Kitchen table.
	draw_rect(Rect2(2260, 300, 180, 100), Palette.INK)
	draw_rect(Rect2(2266, 306, 168, 88), Palette.DAY_SHADOW)
	# Counter strip under the kitchen back wall.
	draw_rect(Rect2(2000, 70, 380, 36), Palette.INK)
	draw_rect(Rect2(2004, 74, 372, 28), Palette.UI_PANEL.darkened(0.15 if night else 0.0))
