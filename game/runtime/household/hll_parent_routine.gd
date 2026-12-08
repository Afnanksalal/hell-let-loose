class_name HllParentRoutine
extends RefCounted
## Where the parent is and what they hear. Pure and clock-free: callers pass the second
## of the phase and the suspicion tier.
##
## By day the parent follows a repeating routine from the tuning (cooking, tidying,
## checking the nursery). At sunset the tier decides: a calm household sleeps, a
## watchful one watches television, an alert one has the monitor on. A noise the parent
## can hear sends them to investigate for a short while, which interrupts the routine.
## Missing objects are noticed when the parent is in the room the object belongs to.

const ADJACENT: Dictionary = {
	&"nursery": [&"hall"],
	&"hall": [&"nursery", &"kitchen", &"bedroom", &"closet", &"bathroom"],
	&"kitchen": [&"hall"],
	&"bedroom": [&"hall"],
	&"closet": [&"hall"],
	&"bathroom": [&"hall"],
}

var investigate_room: StringName = &""
var investigate_until: int = 0
## Items the parent already noticed missing, so one loss is one suspicion.
var noticed: Array[StringName] = []

var _tuning: HllHouseholdTuning


func _init(p_tuning: HllHouseholdTuning) -> void:
	_tuning = p_tuning


## Rooms between two rooms, or -1 when they are not connected.
static func hops(from_room: StringName, to_room: StringName) -> int:
	if not ADJACENT.has(from_room) or not ADJACENT.has(to_room):
		return -1
	var frontier: Array[StringName] = [from_room]
	var seen: Dictionary = {from_room: 0}
	while not frontier.is_empty():
		var current: StringName = frontier.pop_front()
		if current == to_room:
			return seen[current]
		for next: StringName in ADJACENT[current]:
			if not seen.has(next):
				seen[next] = seen[current] + 1
				frontier.append(next)
	return -1


## A phase begins: the parent stops investigating. What they have noticed stays noticed.
func reset() -> void:
	investigate_room = &""
	investigate_until = 0


## Forgets noticed items that are no longer missing (found, put back or cleared away).
func keep_only(missing: Dictionary) -> void:
	var kept: Array[StringName] = []
	for item in noticed:
		if missing.has(item):
			kept.append(item)
	noticed = kept


func investigating(second: int) -> bool:
	return investigate_room != &"" and second < investigate_until


## The routine step the parent is on during the day, or an empty dictionary.
func step_at(second: int) -> Dictionary:
	var in_cycle: int = posmod(second, _tuning.routine_cycle_seconds)
	for step in _tuning.routine_day:
		if in_cycle >= int(step["from"]) and in_cycle < int(step["to"]):
			return step
	return {}


## The parent's room. An investigation overrides the routine.
func room_at(phase: int, second: int, tier: int) -> StringName:
	if investigating(second):
		return investigate_room
	if phase == Phase.Id.DAY:
		var step := step_at(second)
		return StringName(step["room"]) if not step.is_empty() else _tuning.sunset_parent_room
	return StringName(_tuning.tier_info(tier)["sunset_room"])


## What the parent is doing, as a short label for the player.
func activity_at(phase: int, second: int, tier: int) -> String:
	if investigating(second):
		return "Checking out a noise"
	if phase == Phase.Id.DAY:
		var step := step_at(second)
		return String(step.get("label", "Pottering about"))
	return String(_tuning.tier_info(tier)["summary"])


## Can the parent hear a noise of this loudness (0..1) made in `room`?
func hears(room: StringName, loudness: float, phase: int, second: int, tier: int) -> bool:
	if loudness <= 0.0 or not is_finite(loudness):
		return false
	if phase != Phase.Id.DAY and room == &"nursery" and bool(_tuning.tier_info(tier)["monitor"]):
		return true
	var distance := hops(room_at(phase, second, tier), room)
	if distance < 0:
		return false
	var reach: int = (
		_tuning.hearing_hops_loud if loudness >= _tuning.loud_from else _tuning.hearing_hops_quiet
	)
	return distance <= reach


## A noise happens. When the parent hears it they go to investigate. Returns
## {heard, room} where `room` is where they went (empty when not heard).
func on_noise(room: StringName, loudness: float, phase: int, second: int, tier: int) -> Dictionary:
	if not hears(room, loudness, phase, second, tier):
		return {"heard": false, "room": &""}
	investigate_room = room
	investigate_until = second + _tuning.investigate_seconds
	return {"heard": true, "room": room}


## Items among `missing` (id -> home room) that the parent notices now: those whose home
## room they are in and that they have not yet noticed. Marks them noticed.
func notice(missing: Dictionary, phase: int, second: int, tier: int) -> Array[StringName]:
	var here := room_at(phase, second, tier)
	var found: Array[StringName] = []
	var ids: Array = missing.keys()
	ids.sort()
	for item: StringName in ids:
		if missing[item] == here and not noticed.has(item):
			noticed.append(item)
			found.append(item)
	return found


## An item came back: the parent can notice it going missing again.
func forget(item: StringName) -> void:
	noticed.erase(item)


func to_dict() -> Dictionary:
	var names: Array = []
	for item in noticed:
		names.append(String(item))
	return {
		"investigate_room": String(investigate_room),
		"investigate_until": investigate_until,
		"noticed": names,
	}


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["investigate_room", "investigate_until", "noticed"],
		"fields":
		{
			"investigate_room": {"type": "string", "max": 32},
			"investigate_until": {"type": "int", "min": 0, "max": 1000000},
			"noticed": {"type": "array", "max": 64, "items": {"type": "string", "max": 64}},
		},
	}


func restore(data: Dictionary) -> String:
	var problem := HllSchema.validate(data, schema())
	if not problem.is_empty():
		return problem
	var room := StringName(data["investigate_room"])
	if room != &"" and not ADJACENT.has(room):
		return "investigate_room is not a room"
	investigate_room = room
	investigate_until = int(data["investigate_until"])
	noticed.clear()
	for item: String in data["noticed"]:
		noticed.append(StringName(item))
	return ""
