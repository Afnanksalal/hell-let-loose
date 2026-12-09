class_name HllRoomArt
extends RefCounted
## The floor and the props of the three rooms off the hallway (D241): the closet has plank
## floors, a clothes rack and stacked boxes; the bathroom has tiles, a tub and a sink; the
## parents' bedroom has a rose carpet, a bed and a night stand. It is all data (the tables
## below), so the art can be swapped without touching the scene: a floor is a pattern name and
## three colours, a prop is the id of an SVG in `assets/environments/house`.
##
## HllHouseView paints the floors with `draw_floor`; the household scene adds the props from
## `decor` next to HllHouseLayout.DECOR.

const BOARDS: StringName = &"boards"
const TILES: StringName = &"tiles"
const CARPET: StringName = &"carpet"
const PATTERNS: Array[StringName] = [BOARDS, TILES, CARPET]
## The rooms this class paints, in floor-plan order.
const ROOMS: Array[StringName] = [&"closet", &"bathroom", &"bedroom"]
## Height of the shade under the hallway's front wall, in pixels.
const WALL_SHADE: float = 34.0
const BOARD_WIDTH: float = 40.0
const TILE_SIZE: float = 56.0
const CARPET_INSET: float = 16.0
## room -> {pattern, day, night, line, alt}: the floor's base colour by day and at night, the
## colour of its seams, and the second colour of the pattern.
const FLOORS: Dictionary = {
	&"closet":
	{
		"pattern": BOARDS,
		"day": Color("b98d5c"),
		"night": Color("5d4a6c"),
		"line": Color("8a6238"),
		"alt": Color("c9a070"),
	},
	&"bathroom":
	{
		"pattern": TILES,
		"day": Color("bfe7ee"),
		"night": Color("52708c"),
		"line": Color("86bfcc"),
		"alt": Color("d6f1f5"),
	},
	&"bedroom":
	{
		"pattern": CARPET,
		"day": Color("e9a9bb"),
		"night": Color("7b5a88"),
		"line": Color("c4708b"),
		"alt": Color("f4c6d2"),
	},
}
## [room, art, floor point, scale, flipped]. A prop stands clear of the hallway doors (the
## closet's at x 1080 to 1200, the bathroom's at 1400 to 1520, the bedroom's at 1720 to 1840).
const PROPS: Array[Array] = [
	[&"closet", &"clothes_rack", Vector2(1050, 575), 1.0, false],
	[&"closet", &"box_stack", Vector2(1235, 650), 1.0, false],
	[&"closet", &"laundry_basket", Vector2(1130, 710), 0.8, false],
	[&"bathroom", &"bathtub", Vector2(1540, 585), 0.9, false],
	[&"bathroom", &"sink", Vector2(1340, 535), 1.0, false],
	[&"bathroom", &"toy_duck", Vector2(1460, 690), 0.9, false],
	[&"bedroom", &"bed", Vector2(1715, 725), 1.0, false],
	[&"bedroom", &"nightstand", Vector2(1865, 705), 1.0, false],
	[&"bedroom", &"lamp", Vector2(1665, 480), 0.9, false],
]


## The rectangle of a room this class paints, or an empty one for any other room.
static func rect_of(room: StringName) -> Rect2:
	match room:
		&"closet":
			return HllHouseLayout.CLOSET
		&"bathroom":
			return HllHouseLayout.BATHROOM
		&"bedroom":
			return HllHouseLayout.BEDROOM
	return Rect2()


## The floor data of a room, or {} for a room with none.
static func floor_of(room: StringName) -> Dictionary:
	return FLOORS.get(room, {})


## The props of a room, as rows of PROPS.
static func props_in(room: StringName) -> Array[Array]:
	var out: Array[Array] = []
	for row: Array in PROPS:
		if row[0] == room:
			out.append(row)
	return out


## Every prop as a row shaped like HllHouseLayout.DECOR: [art, floor point, scale, flipped].
static func decor() -> Array[Array]:
	var out: Array[Array] = []
	for row: Array in PROPS:
		out.append([row[1], row[2], row[3], row[4]])
	return out


## Paints the floor of `room` on `canvas`, by day or at night. A room with no floor data is
## left alone.
static func draw_floor(canvas: CanvasItem, room: StringName, night: bool) -> void:
	var data := floor_of(room)
	if data.is_empty():
		return
	var area := rect_of(room)
	# A painted room plate (A4) replaces the drawn pattern.
	var plate: String = (
		"res://assets/environments/room_%s_%s.svg" % [room, "night" if night else "day"]
	)
	if HllHouseArt.has_art(plate):
		canvas.draw_texture_rect(HllHouseArt.texture(plate, 1.0), area, false)
		return
	var base: Color = data["night"] if night else data["day"]
	var line: Color = data["line"]
	var alt: Color = data["alt"]
	if night:
		line = line.darkened(0.45)
		alt = alt.darkened(0.45)
	canvas.draw_rect(area, base)
	match data["pattern"]:
		BOARDS:
			_boards(canvas, area, line, alt)
		TILES:
			_tiles(canvas, area, line, alt)
		CARPET:
			_carpet(canvas, area, line, alt)
	canvas.draw_rect(
		Rect2(area.position, Vector2(area.size.x, WALL_SHADE)), Color(Palette.INK, 0.3)
	)


static func _boards(canvas: CanvasItem, area: Rect2, line: Color, alt: Color) -> void:
	var index := 0
	var x := area.position.x
	while x < area.end.x:
		var width := minf(BOARD_WIDTH, area.end.x - x)
		if index % 2 == 1:
			canvas.draw_rect(Rect2(x, area.position.y, width, area.size.y), Color(alt, 0.45))
		canvas.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), line, 3.0)
		# A knot in some boards, so the planks do not read as stripes.
		if index % 3 == 0:
			var knot := Vector2(x + width * 0.5, area.position.y + 70.0 + float(index % 5) * 52.0)
			canvas.draw_circle(knot, 5.0, line)
		x += BOARD_WIDTH
		index += 1


static func _tiles(canvas: CanvasItem, area: Rect2, line: Color, alt: Color) -> void:
	var row := 0
	var y := area.position.y
	while y < area.end.y:
		var column := 0
		var x := area.position.x
		while x < area.end.x:
			var tile := Rect2(
				x, y, minf(TILE_SIZE, area.end.x - x), minf(TILE_SIZE, area.end.y - y)
			)
			if (row + column) % 2 == 0:
				canvas.draw_rect(tile, alt)
			x += TILE_SIZE
			column += 1
		y += TILE_SIZE
		row += 1
	_seams(canvas, area, line)


static func _seams(canvas: CanvasItem, area: Rect2, line: Color) -> void:
	var x := area.position.x
	while x <= area.end.x:
		canvas.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), line, 2.0)
		x += TILE_SIZE
	var y := area.position.y
	while y <= area.end.y:
		canvas.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), line, 2.0)
		y += TILE_SIZE


static func _carpet(canvas: CanvasItem, area: Rect2, line: Color, alt: Color) -> void:
	var inner := area.grow(-CARPET_INSET)
	canvas.draw_rect(inner, alt, false, 6.0)
	var row := 0
	var y := inner.position.y + 24.0
	while y < inner.end.y - 8.0:
		var x := inner.position.x + (14.0 if row % 2 == 0 else 34.0)
		while x < inner.end.x - 8.0:
			canvas.draw_circle(Vector2(x, y), 3.0, line)
			x += 40.0
		y += 30.0
		row += 1
