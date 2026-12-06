class_name HllHouseMemory
extends RefCounted
## What the house remembers (D193): marks, scars and heirlooms. It belongs to
## `HllWorldMemory`, which owns the generation counter and the save section; the
## neighbours' side of the world's memory lives there. Plain state with caps, every
## method refuses bad input with a message and leaves the state as it was.

const MAX_MARKS: int = 64
const MAX_HEIRLOOMS: int = 64
const MAX_CAUSE: int = 200
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

## The generation new marks and heirlooms are stamped with. The owner keeps it current.
var generation: int = 1
var marks: Array[Dictionary] = []
var heirlooms: Array[Dictionary] = []

var _id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)


## Leaves a mark in `room`. Returns "" (the mark is `marks.size() - 1`) or the problem.
func add_mark(part: StringName, room: StringName, cause: String, day: int) -> String:
	if _id_pattern.search(String(part)) == null or _id_pattern.search(String(room)) == null:
		return "a mark needs a part id and a room id"
	if cause.strip_edges().is_empty() or cause.length() > MAX_CAUSE:
		return "a mark needs a cause of up to %d characters" % MAX_CAUSE
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	if marks.size() >= MAX_MARKS:
		return "the house cannot take more than %d marks" % MAX_MARKS
	(
		marks
		. append(
			{
				"part": part,
				"room": room,
				"day": day,
				"generation": generation,
				"cause": cause,
				"repaired": false,
				"repair_style": "",
				"repaired_day": -1,
			}
		)
	)
	return ""


## Repairs mark number `index`. The mark stays as a scar that remembers the repair.
func repair(index: int, style: StringName, day: int) -> String:
	if index < 0 or index >= marks.size():
		return "there is no mark %d" % index
	if bool(marks[index]["repaired"]):
		return "mark %d is already repaired" % index
	if _id_pattern.search(String(style)) == null:
		return "repair style '%s' is not lower snake case" % style
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	var entry: Dictionary = marks[index]
	entry["repaired"] = true
	entry["repair_style"] = style
	entry["repaired_day"] = day
	return ""


## Unrepaired marks in `room`: how worn it looks.
func wear(room: StringName) -> int:
	var total := 0
	for entry in marks:
		if entry["room"] == room and not bool(entry["repaired"]):
			total += 1
	return total


## Indexes of the marks in `room`, repaired ones included.
func mark_indexes(room: StringName) -> Array[int]:
	var out: Array[int] = []
	for i in marks.size():
		if marks[i]["room"] == room:
			out.append(i)
	return out


func has_heirloom(id: StringName) -> bool:
	for entry in heirlooms:
		if entry["id"] == id:
			return true
	return false


## Passes `id` down. It is marked with the generation it came from.
func add_heirloom(id: StringName, cause: String, day: int) -> String:
	if _id_pattern.search(String(id)) == null:
		return "heirloom id '%s' is not lower snake case" % id
	if has_heirloom(id):
		return "'%s' is already an heirloom" % id
	if cause.strip_edges().is_empty() or cause.length() > MAX_CAUSE:
		return "an heirloom needs a cause of up to %d characters" % MAX_CAUSE
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	if heirlooms.size() >= MAX_HEIRLOOMS:
		return "there is no room for more than %d heirlooms" % MAX_HEIRLOOMS
	heirlooms.append({"id": id, "cause": cause, "day": day, "generation": generation})
	return ""


## The house's part of the world's saved section.
func to_dict() -> Dictionary:
	return {"marks": marks.duplicate(true), "heirlooms": heirlooms.duplicate(true)}


static func default_dict() -> Dictionary:
	return {"marks": [], "heirlooms": []}


## The schema of the `marks` and `heirlooms` fields: {"marks": spec, "heirlooms": spec}.
static func field_specs() -> Dictionary:
	var id_text := {"type": "string", "min": 1, "max": 64, "pattern": ID_PATTERN}
	var cause := {"type": "string", "min": 1, "max": MAX_CAUSE}
	var day := {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY}
	var gen := {"type": "int", "min": 1, "max": HllWorldMemory.MAX_GENERATION}
	var mark_spec := {
		"type": "dict",
		"strict": true,
		"required":
		["part", "room", "day", "generation", "cause", "repaired", "repair_style", "repaired_day"],
		"fields":
		{
			"part": id_text,
			"room": id_text,
			"day": day,
			"generation": gen,
			"cause": cause,
			"repaired": {"type": "bool"},
			"repair_style": {"type": "string", "max": 64, "pattern": "^([a-z][a-z0-9_]*)?$"},
			"repaired_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
		},
	}
	var heirloom_spec := {
		"type": "dict",
		"strict": true,
		"required": ["id", "cause", "day", "generation"],
		"fields": {"id": id_text, "cause": cause, "day": day, "generation": gen},
	}
	return {
		"marks": {"type": "array", "max": MAX_MARKS, "items": mark_spec},
		"heirlooms": {"type": "array", "max": MAX_HEIRLOOMS, "items": heirloom_spec},
	}


## Why the `marks` and `heirlooms` of `source` (already shape-checked) cannot be loaded, or "".
static func validate_dict(source: Dictionary) -> String:
	if _has_duplicate_heirloom(source["heirlooms"]):
		return "$.memory.heirlooms: an heirloom is listed twice"
	for item: Dictionary in source["marks"]:
		var has_repair := not String(item["repair_style"]).is_empty()
		if bool(item["repaired"]) != has_repair or has_repair != (int(item["repaired_day"]) >= 0):
			return "$.memory.marks: repair fields do not match"
	return ""


## Replaces the marks and heirlooms with those of a checked `source`.
func load_dict(source: Dictionary) -> void:
	marks = []
	for item: Dictionary in source["marks"]:
		item["part"] = StringName(item["part"])
		item["room"] = StringName(item["room"])
		marks.append(item)
	heirlooms = []
	for item: Dictionary in source["heirlooms"]:
		item["id"] = StringName(item["id"])
		heirlooms.append(item)


static func _has_duplicate_heirloom(list: Array) -> bool:
	var seen: Dictionary = {}
	for item: Dictionary in list:
		if seen.has(item["id"]):
			return true
		seen[item["id"]] = true
	return false
