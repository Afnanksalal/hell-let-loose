class_name HllHouseLayout
extends RefCounted
## Fixed floor plan: nursery, hallway and kitchen side by side, about three screens wide,
## and three small rooms behind doors in the hallway's front wall: the closet, the bathroom and
## the parents' bedroom (D232). Coordinates are world pixels.

const WORLD: Rect2 = Rect2(0, 0, 2880, 780)
const NURSERY: Rect2 = Rect2(0, 0, 960, 540)
const HALLWAY: Rect2 = Rect2(960, 126, 960, 274)
const KITCHEN: Rect2 = Rect2(1920, 0, 960, 540)
## The rooms off the hallway. A baby is in one of them once it is past the hallway's front
## wall (`SIDE_ROOM_Y`).
const CLOSET: Rect2 = Rect2(1000, 424, 280, 336)
const BATHROOM: Rect2 = Rect2(1320, 424, 280, 336)
const BEDROOM: Rect2 = Rect2(1640, 424, 264, 336)
const SIDE_ROOM_Y: float = 424.0
## Height of the painted back wall in the nursery and kitchen.
const BACK_WALL: float = 90.0
const HALL_BACK_WALL: float = 104.0

## The household's rooms this floor plan has: every room of HllHouseholdTuning.ROOMS.
const FLOOR_ROOMS: Array[StringName] = [
	&"nursery", &"hall", &"kitchen", &"closet", &"bathroom", &"bedroom"
]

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
	# The hallway's front wall, with a door to the closet, the bathroom and the bedroom.
	Rect2(960, 400, 120, 24),
	Rect2(1200, 400, 200, 24),
	Rect2(1520, 400, 200, 24),
	Rect2(1840, 400, 80, 24),
	# The rooms off the hallway: outer walls and the walls between them.
	Rect2(976, 424, 24, 360),
	Rect2(1280, 424, 40, 336),
	Rect2(1600, 424, 40, 336),
	Rect2(1904, 424, 24, 360),
	Rect2(976, 760, 952, 24),
	Rect2(1920, -24, 960, 114),
	Rect2(1920, 540, 960, 24),
	Rect2(1920, 90, 24, 160),
	Rect2(1920, 390, 24, 150),
	Rect2(2880, -24, 24, 588),
]

## [kind, prompt, position, radius]
const INTERACTABLES: Array[Array] = [
	[&"crib", "E  Climb in the crib", Vector2(160, 200), 80.0],
	[&"flashlight", "E  Grab the flashlight", Vector2(470, 175), 60.0],
	[&"blanket", "E  Grab your blanket", Vector2(320, 430), 60.0],
	[&"toy_pile", "E  Throw a toy", Vector2(470, 470), 60.0],
	[&"toy_chest", "E  Hide in the toy chest", Vector2(780, 450), 70.0],
	[&"craft_table", "E  Tinker at the craft table", Vector2(660, 230), 64.0],
	[&"memory_box", "E  Open the memory box", Vector2(110, 470), 60.0],
	[&"vase", "E  Nudge the vase", Vector2(1400, 262), 60.0],
	[&"dog", "E  Feed the dog a cookie", Vector2(1760, 345), 64.0],
	[&"cookie_jar", "E  Raid the cookie jar", Vector2(2150, 120), 60.0],
	[&"bottle", "E  Drink the bottle", Vector2(2300, 340), 60.0],
	[&"window", "Reach the window", Vector2(2587, 112), 56.0],
	[&"door", "Reach the front door", Vector2(2850, 330), 60.0],
]

## Floor props: [art, floor point, scale, flipped]. Walkable, y-sorted with the babies.
const DECOR: Array[Array] = [
	[&"bookshelf", Vector2(520, 132), 0.85, false],
	[&"plant", Vector2(905, 178), 0.85, false],
	[&"blocks", Vector2(385, 446), 0.9, false],
	[&"plant", Vector2(1040, 262), 0.85, false],
	[&"plant", Vector2(1880, 262), 0.85, true],
	[&"counter", Vector2(2190, 118), 0.75, false],
	[&"fridge", Vector2(2425, 118), 0.75, false],
	[&"table", Vector2(2330, 410), 0.9, false],
	[&"chair", Vector2(2215, 420), 0.8, false],
	[&"chair", Vector2(2445, 420), 0.8, true],
	[&"plant", Vector2(2810, 150), 0.85, false],
	[&"lamp", Vector2(70, 130), 0.9, false],
	[&"night_light", Vector2(250, 126), 0.9, false],
	[&"toy_duck", Vector2(470, 470), 0.9, false],
	[&"toy_train", Vector2(640, 500), 0.9, false],
	[&"laundry_basket", Vector2(880, 300), 0.8, false],
	[&"sofa", Vector2(1330, 240), 0.8, false],
	[&"tv_stand", Vector2(1650, 238), 0.7, false],
	[&"stairs_gate", Vector2(1880, 372), 0.6, false],
	[&"high_chair", Vector2(2110, 440), 0.85, false],
	[&"cereal_box", Vector2(2330, 330), 0.7, false],
	[&"bottle", Vector2(2300, 340), 0.7, false],
	[&"laundry_basket", Vector2(1120, 560), 0.8, false],
	[&"bookshelf", Vector2(1210, 470), 0.7, false],
	[&"toy_duck", Vector2(1460, 600), 0.9, false],
	[&"plant", Vector2(1550, 470), 0.8, true],
	[&"lamp", Vector2(1690, 470), 0.9, false],
	[&"sofa", Vector2(1780, 640), 0.6, false],
]
## Wall windows: centers in the back wall band, lined up with the sun patches baked into the
## room floors (nursery 207 and 707, kitchen 2587).
const WINDOWS: Array[Vector2] = [Vector2(207, 54), Vector2(707, 54), Vector2(2587, 54)]
const FRAMES: Array[Vector2] = [
	Vector2(880, 44),
	Vector2(1085, 176),
	Vector2(1195, 176),
	Vector2(1700, 176),
	Vector2(1810, 176),
	Vector2(2700, 44),
]
const FRONT_DOOR: Vector2 = Vector2(2842, 330)
const CLOCK: Vector2 = Vector2(1500, 172)
const RUG_ROUND: Vector2 = Vector2(560, 352)
const RUG_KITCHEN: Vector2 = Vector2(2330, 395)
const RUG_RUNNER: Vector2 = Vector2(1500, 320)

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


## The room (an HllHouseholdTuning room id) a floor position is in.
static func room_at(pos: Vector2) -> StringName:
	if pos.x < HALLWAY.position.x:
		return &"nursery"
	if pos.x >= KITCHEN.position.x:
		return &"kitchen"
	if pos.y < SIDE_ROOM_Y:
		return &"hall"
	if pos.x < BATHROOM.position.x:
		return &"closet"
	if pos.x < BEDROOM.position.x:
		return &"bathroom"
	return &"bedroom"


## Where an interactable stands, or INF when there is none of that kind. The host measures
## a player's reach from this, never from a distance the client claims.
static func interactable_position(kind: StringName) -> Vector2:
	for row: Array in INTERACTABLES:
		if row[0] == kind:
			return row[2]
	return Vector2.INF


## A point in a room, where the parent stands when the household puts them there.
static func room_anchor(room: StringName) -> Vector2:
	match room:
		&"nursery":
			return Vector2(620, 330)
		&"kitchen":
			return Vector2(2200, 300)
		&"closet":
			return CLOSET.get_center()
		&"bathroom":
			return BATHROOM.get_center()
		&"bedroom":
			return BEDROOM.get_center()
	return Vector2(1440, 320)


static func route() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step: Array in ROUTE:
		out.append({"pos": step[0], "pause": step[1]})
	return out
