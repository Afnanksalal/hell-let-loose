class_name HllHouseView
extends Node2D
## Paints the house: plank and tile floors, papered walls with trim and a soft
## shadow, windows, pictures, rugs and (at bedtime) moonlight shafts.
## Day is warm, bedtime is cool.

const PLANK_H: float = 36.0
const TILE: float = 60.0

var night: bool = false


func _draw() -> void:
	var floor_col: Color = Palette.NIGHT_FLOOR.lightened(0.3) if night else Palette.DAY_FLOOR
	var wall_col: Color = Palette.NIGHT_WALL.lightened(0.18) if night else Palette.DAY_WALL
	var trim_col: Color = Palette.NIGHT_WALL.lightened(0.5) if night else Color("#d9884a")
	draw_rect(HllHouseLayout.WORLD.grow(60.0), Palette.INK)
	_planks(Rect2(0, 90, 960, 450), floor_col, 0)
	_planks(Rect2(960, 230, 960, 170), floor_col.lightened(0.06), 5)
	_tiles(Rect2(1920, 90, 960, 450))
	# Side walls and low edges.
	for wall: Rect2 in HllHouseLayout.WALLS:
		draw_rect(wall, wall_col.darkened(0.3))
		draw_rect(wall, Palette.INK, false, Palette.OUTLINE_PX)
	_rugs()
	_wall(Rect2(0, 0, 960, HllHouseLayout.BACK_WALL), wall_col, trim_col)
	_wall(Rect2(960, 126, 960, HllHouseLayout.HALL_BACK_WALL), wall_col, trim_col)
	_wall(Rect2(1920, 0, 960, HllHouseLayout.BACK_WALL), wall_col, trim_col)
	_wall_props()
	_light_shafts()


func _hash(a: int, b: int) -> float:
	return fposmod(sin(float(a) * 12.9898 + float(b) * 78.233) * 43758.5453, 1.0)


func _planks(room: Rect2, base: Color, seed_offset: int) -> void:
	var seam: Color = Color(Palette.INK, 0.28)
	var row: int = 0
	var y: float = room.position.y
	while y < room.end.y:
		var h: float = minf(PLANK_H, room.end.y - y)
		var x: float = room.position.x - _hash(row, seed_offset) * 150.0
		var k: int = 0
		while x < room.end.x:
			var length: float = 150.0 + _hash(row + seed_offset, k) * 100.0
			var v: float = _hash(row * 7 + seed_offset, k * 3) - 0.5
			var col: Color = base.lightened(v * 0.12) if v > 0.0 else base.darkened(-v * 0.18)
			var left: float = maxf(x, room.position.x)
			var right: float = minf(x + length, room.end.x)
			if right > left:
				draw_rect(Rect2(left, y, right - left, h), col)
				draw_rect(Rect2(left, y, right - left, 3.0), Color(Color.WHITE, 0.13))
				draw_rect(Rect2(left, y + h - 3.0, right - left, 3.0), Color(Palette.INK, 0.12))
				draw_line(Vector2(left, y), Vector2(left, y + h), seam, 2.0)
				# A knot every so often.
				if _hash(row + 3, k + seed_offset) > 0.82:
					var knot := Vector2(left + (right - left) * 0.6, y + h * 0.5)
					draw_circle(knot, 4.0, Color(Palette.INK, 0.18))
					draw_arc(knot, 6.5, 0.0, TAU, 12, Color(Palette.INK, 0.12), 1.5)
			x += length
			k += 1
		draw_line(Vector2(room.position.x, y + h), Vector2(room.end.x, y + h), seam, 2.0)
		y += PLANK_H
		row += 1


func _tiles(room: Rect2) -> void:
	var light: Color = Palette.NIGHT_WALL.lightened(0.45) if night else Palette.DAY_WALL
	var dark: Color = Palette.NIGHT_FLOOR.lightened(0.4) if night else Palette.DAY_BG
	var ty: int = 0
	var y: float = room.position.y
	while y < room.end.y:
		var tx: int = 0
		var x: float = room.position.x
		while x < room.end.x:
			var h: float = minf(TILE, room.end.y - y)
			var col: Color = light if (tx + ty) % 2 == 0 else dark
			draw_rect(Rect2(x, y, TILE, h), col)
			draw_rect(Rect2(x, y, TILE, 3.0), Color(Color.WHITE, 0.2))
			x += TILE
			tx += 1
		y += TILE
		ty += 1
	var grout: Color = Color(Palette.INK, 0.14)
	var gx: float = room.position.x
	while gx <= room.end.x:
		draw_line(Vector2(gx, room.position.y), Vector2(gx, room.end.y), grout, 2.0)
		gx += TILE
	var gy: float = room.position.y
	while gy <= room.end.y:
		draw_line(Vector2(room.position.x, gy), Vector2(room.end.x, gy), grout, 2.0)
		gy += TILE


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


func _wall(band: Rect2, wall_col: Color, trim_col: Color) -> void:
	draw_rect(band, wall_col)
	# Wallpaper pattern: little diamonds in two staggered rows.
	var pat: Color = wall_col.darkened(0.09)
	var row: int = 0
	var py: float = band.position.y + 22.0
	while py < band.end.y - 34.0:
		var px: float = band.position.x + (24.0 if row % 2 == 0 else 48.0)
		while px < band.end.x:
			var d := 6.0
			draw_colored_polygon(
				PackedVector2Array(
					[
						Vector2(px, py - d),
						Vector2(px + d, py),
						Vector2(px, py + d),
						Vector2(px - d, py)
					]
				),
				pat
			)
			px += 48.0
		py += 24.0
		row += 1
	# Crown line, wainscot and baseboard.
	draw_rect(Rect2(band.position.x, band.position.y, band.size.x, 6.0), trim_col)
	var wain := Rect2(band.position.x, band.end.y - 34.0, band.size.x, 22.0)
	draw_rect(wain, wall_col.darkened(0.14))
	draw_rect(Rect2(wain.position.x, wain.position.y, wain.size.x, 4.0), trim_col)
	var x: float = band.position.x + 40.0
	while x < band.end.x:
		draw_line(
			Vector2(x, wain.position.y + 4.0), Vector2(x, wain.end.y), Color(Palette.INK, 0.14), 2.0
		)
		x += 80.0
	draw_rect(Rect2(band.position.x, band.end.y - 12.0, band.size.x, 12.0), trim_col)
	draw_rect(Rect2(band.position.x, band.end.y - 12.0, band.size.x, 3.0), Color(Color.WHITE, 0.25))
	draw_line(
		Vector2(band.position.x, band.end.y),
		Vector2(band.end.x, band.end.y),
		Palette.INK,
		Palette.OUTLINE_PX
	)
	# Soft shadow cast on the floor.
	var top: float = band.end.y + 2.0
	var shade := Color(Palette.INK, 0.34)
	var clear := Color(Palette.INK, 0.0)
	draw_polygon(
		PackedVector2Array(
			[
				Vector2(band.position.x, top),
				Vector2(band.end.x, top),
				Vector2(band.end.x, top + 30.0),
				Vector2(band.position.x, top + 30.0)
			]
		),
		PackedColorArray([shade, shade, clear, clear])
	)


func _wall_props() -> void:
	var window_art: StringName = &"window_night" if night else &"window_day"
	for pos: Vector2 in HllHouseLayout.WINDOWS:
		HllHouseArt.draw_prop(self, window_art, pos, 1.0, false, true)
	for pos: Vector2 in HllHouseLayout.FRAMES:
		HllHouseArt.draw_prop(self, &"frame", pos, 0.9, false, true)
	HllHouseArt.draw_prop(self, &"door", HllHouseLayout.FRONT_DOOR, 1.0, false, true)
	_clock(HllHouseLayout.CLOCK)


func _clock(at: Vector2) -> void:
	draw_circle(at, 30.0, Palette.INK)
	draw_circle(at, 25.0, Palette.UI_PANEL)
	for i in range(12):
		var dir := Vector2.from_angle(float(i) / 12.0 * TAU)
		draw_line(at + dir * 19.0, at + dir * 23.0, Palette.INK, 2.0)
	draw_line(at, at + Vector2(0, -16), Palette.INK, 3.5)
	draw_line(at, at + Vector2(10, 4), Palette.DAY_ACCENT, 3.5)
	draw_circle(at, 3.5, Palette.INK)


## Sun (day) or moon (bedtime) shafts falling through each window.
func _light_shafts() -> void:
	var col: Color = Palette.MOONLIGHT if night else Palette.PERFECT
	var strong := Color(col, 0.34 if night else 0.2)
	var none := Color(col, 0.0)
	for pos: Vector2 in HllHouseLayout.WINDOWS:
		var top: float = pos.y + 42.0
		var left: float = pos.x - 46.0
		var right: float = pos.x + 46.0
		var drift: float = 90.0
		draw_polygon(
			PackedVector2Array(
				[
					Vector2(left, top),
					Vector2(right, top),
					Vector2(right + drift, top + 250.0),
					Vector2(left + drift, top + 250.0)
				]
			),
			PackedColorArray([strong, strong, none, none])
		)
		# The window bars show up as darker stripes in the shaft.
		var mid: float = pos.x + 2.0
		draw_polygon(
			PackedVector2Array(
				[
					Vector2(mid - 3.0, top),
					Vector2(mid + 3.0, top),
					Vector2(mid + 3.0 + drift, top + 250.0),
					Vector2(mid - 3.0 + drift, top + 250.0)
				]
			),
			PackedColorArray(
				[
					Color(Palette.INK, 0.12),
					Color(Palette.INK, 0.12),
					Color(Palette.INK, 0.0),
					Color(Palette.INK, 0.0)
				]
			)
		)
