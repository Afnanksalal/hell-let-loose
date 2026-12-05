class_name HllHouseLayout
extends RefCounted
## Fixed floor plan: nursery, hallway and kitchen side by side, about three
## screens wide. Coordinates are world pixels.

const WORLD: Rect2 = Rect2(0, 0, 2880, 540)
const NURSERY: Rect2 = Rect2(0, 0, 960, 540)
const HALLWAY: Rect2 = Rect2(960, 126, 960, 274)
const KITCHEN: Rect2 = Rect2(1920, 0, 960, 540)
## Height of the painted back wall in the nursery and kitchen.
const BACK_WALL: float = 90.0
const HALL_BACK_WALL: float = 104.0

const BABY_START: Vector2 = Vector2(280, 340)
const CRIB_POS: Vector2 = Vector2(160, 190)
const CRIB_PLOP: Vector2 = Vector2(150, 285)

## Solid wall rectangles (layer 1).
const WALLS: Array[Rect2] = [
	Rect2(-24, -24, 24, 588),
	Rect2(0, -24, 960, 114),
	Rect2(0, 540, 960, 24),
	Rect2(936, 90, 24, 160),
	Rect2(936, 390, 24, 150),
	Rect2(960, 126, 960, 104),
	Rect2(960, 400, 960, 24),
	Rect2(1920, -24, 960, 114),
	Rect2(1920, 540, 960, 24),
	Rect2(1920, 90, 24, 160),
	Rect2(1920, 390, 24, 150),
	Rect2(2880, -24, 24, 588),
]

## [kind, prompt, position, radius]
const INTERACTABLES: Array[Array] = [
	[&"crib", "E  Climb in the crib", Vector2(160, 200), 100.0],
	[&"flashlight", "E  Grab the flashlight", Vector2(470, 175), 60.0],
	[&"toy_chest", "E  Hide in the toy chest", Vector2(780, 450), 70.0],
	[&"vase", "E  Nudge the vase", Vector2(1400, 262), 60.0],
	[&"dog", "E  Feed the dog a cookie", Vector2(1760, 345), 64.0],
	[&"cookie_jar", "E  Raid the cookie jar", Vector2(2150, 120), 60.0],
	[&"window", "Reach the window", Vector2(2540, 112), 56.0],
	[&"door", "Reach the front door", Vector2(2850, 330), 60.0],
]

const ROUTE: Array[Array] = [
	[Vector2(520, 400), 2.5],
	[Vector2(820, 250), 1.0],
	[Vector2(1100, 320), 0.0],
	[Vector2(1520, 320), 1.0],
	[Vector2(2100, 330), 0.0],
	[Vector2(2330, 210), 2.5],
	[Vector2(2650, 410), 2.0],
	[Vector2(2100, 330), 0.0],
	[Vector2(1520, 320), 1.0],
	[Vector2(1100, 320), 0.0],
]
const PARENT_START: Vector2 = Vector2(820, 250)


static func route() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step: Array in ROUTE:
		out.append({"pos": step[0], "pause": step[1]})
	return out
