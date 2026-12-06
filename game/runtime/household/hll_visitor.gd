class_name HllVisitor
extends RefCounted
## The neighbour who visits the house on a day of the plan (D243). The host owns the only
## writable copy. Where the neighbour stands is a pure function of the household's second
## (`position_at`), so nothing but the mood and the line has to be remembered, and a client
## shows the neighbour from the household's view (`view`) alone.
##
## The neighbour walks a small route from the front door through the kitchen and leaves by the
## door at the end of the day (sunset). A baby that stands close can wave (`GESTURE_WAVE`) or
## prank (`GESTURE_PRANK`); the neighbour then turns fond or annoyed for a while and says a
## line (the line comes from the variety engine, see HllWorldFront.note_visit).

const GESTURE_WAVE: StringName = &"wave"
const GESTURE_PRANK: StringName = &"prank"
const GESTURES: Array[StringName] = [GESTURE_WAVE, GESTURE_PRANK]
const MOOD_CALM: StringName = &"calm"
const MOOD_FOND: StringName = &"fond"
const MOOD_ANNOYED: StringName = &"annoyed"
const MOODS: Array[StringName] = [MOOD_CALM, MOOD_FOND, MOOD_ANNOYED]
## How far a baby may stand from the neighbour to wave or prank, in pixels.
const REACH: float = 150.0
## How long a mood and a line last, in household seconds.
const MOOD_SECONDS: int = 12
const LINE_SECONDS: int = 10
## The second the neighbour first speaks (they have just come in through the front door).
const ARRIVAL_SECOND: int = 6
const MAX_NAME: int = 64
const MAX_LINE: int = 160
## The route: [second, position]. The neighbour comes in at the first stop and is gone after
## the last one.
const ROUTE: Array[Array] = [
	[0, Vector2(2842, 330)],
	[6, Vector2(2650, 420)],
	[18, Vector2(2330, 470)],
	[34, Vector2(2200, 330)],
	[50, Vector2(2330, 470)],
	[70, Vector2(2650, 420)],
	[82, Vector2(2842, 330)],
]

var id: StringName = &""
var visitor_name: String = ""
## The day the neighbour visits, or -1 when nobody does.
var day: int = -1
var mood: StringName = MOOD_CALM
var line: String = ""

var _mood_until: int = -1
var _line_until: int = -1


## The neighbour `p_id` called `p_name` visits on `p_day`. A name that cannot be shown means
## nobody visits. Returns "" or the problem.
func arrive(p_id: StringName, p_name: String, p_day: int) -> String:
	leave()
	var clean := p_name.strip_edges()
	if String(p_id).is_empty() or clean.is_empty() or clean.length() > MAX_NAME or p_day < 0:
		return "that neighbour cannot visit"
	for i in clean.length():
		if clean.unicode_at(i) < 32 or clean[i] in ["{", "}", "[", "]"]:
			return "that neighbour cannot visit"
	id = p_id
	visitor_name = clean
	day = p_day
	return ""


## Nobody visits.
func leave() -> void:
	id = &""
	visitor_name = ""
	day = -1
	mood = MOOD_CALM
	line = ""
	_mood_until = -1
	_line_until = -1


## True while the neighbour is in the house on `p_day` at household second `second`.
func present(p_day: int, second: int) -> bool:
	return (
		not String(id).is_empty()
		and p_day == day
		and second >= 0
		and second <= int(ROUTE[ROUTE.size() - 1][0])
	)


## Where the neighbour stands at `second` (INF when there is no such second).
static func position_at(second: int) -> Vector2:
	if second < 0 or second > int(ROUTE[ROUTE.size() - 1][0]):
		return Vector2.INF
	for i in range(1, ROUTE.size()):
		var to_second: int = ROUTE[i][0]
		if second <= to_second:
			var from_second: int = ROUTE[i - 1][0]
			var along := float(second - from_second) / float(to_second - from_second)
			return (ROUTE[i - 1][1] as Vector2).lerp(ROUTE[i][1], along)
	return ROUTE[ROUTE.size() - 1][1]


## True when a baby at `pos` is close enough to gesture at the neighbour.
func in_reach(p_day: int, second: int, pos: Vector2) -> bool:
	return present(p_day, second) and pos.distance_to(position_at(second)) <= REACH


## The neighbour answers a gesture: a wave makes them fond, a prank annoyed. Returns "" or why
## it did nothing.
func react(gesture: StringName, p_day: int, second: int) -> String:
	if not GESTURES.has(gesture):
		return "that is not something to do to a neighbour"
	if not present(p_day, second):
		return "nobody is here"
	mood = MOOD_FOND if gesture == GESTURE_WAVE else MOOD_ANNOYED
	_mood_until = second + MOOD_SECONDS
	return ""


## The neighbour says `text` for a while. Text that is empty or too long is ignored.
func say(text: String, second: int) -> bool:
	var clean := text.strip_edges()
	if clean.is_empty() or clean.length() > MAX_LINE:
		return false
	line = clean
	_line_until = second + LINE_SECONDS
	return true


## What a screen needs, or {} when the neighbour is not in the house: {id, name, x, y, mood,
## line}. A mood or a line that ran out is gone.
func view(p_day: int, second: int) -> Dictionary:
	if not present(p_day, second):
		return {}
	var at := position_at(second)
	return {
		"id": String(id),
		"name": visitor_name,
		"x": at.x,
		"y": at.y,
		"mood": String(mood if second <= _mood_until else MOOD_CALM),
		"line": line if second <= _line_until else "",
	}
