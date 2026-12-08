class_name HllUnlocks
extends RefCounted
## What the party has opened so far (D190). Other systems gate content by unlock id:
## `is_unlocked(id)` asks, `grant(id, cause)` opens. Every unlock keeps the cause it
## was opened for, so the game can say "you discovered X because Y".
##
## The host owns the only writable copy. The list is saved in the campaign section
## `world` (see HllWorld). Loaded data is untrusted and validated before it is used.

const MAX_UNLOCKS: int = 512
const MAX_CAUSE: int = 200
const MAX_SEQ: int = 1000000
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

## The day recorded for grants made now. The owner of the calendar keeps it current.
var day: int = 0

## unlock id -> {"cause": String, "day": int, "seq": int}
var _entries: Dictionary = {}
var _next_seq: int = 1
var _id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)


## True when `id` is open. The empty id is always open: content without a gate names none.
func is_unlocked(id: StringName) -> bool:
	return id == &"" or _entries.has(id)


## Opens `id` for `cause`. True when it was newly opened, false when it was already
## open or the request is invalid (see `try_grant` for the reason).
func grant(id: StringName, cause: String) -> bool:
	return try_grant(id, cause).is_empty()


## Opens `id`. Returns "" on success or why nothing changed.
func try_grant(id: StringName, cause: String) -> String:
	var problem := check_grant(id, cause)
	if not problem.is_empty():
		return problem
	if _entries.has(id):
		return "already unlocked"
	_entries[id] = {"cause": cause, "day": day, "seq": _next_seq}
	_next_seq += 1
	return ""


## Why `id` could not be granted for `cause`, or "". Does not look at what is open.
func check_grant(id: StringName, cause: String) -> String:
	if _id_pattern.search(String(id)) == null:
		return "unlock id '%s' is not lower snake case" % id
	if cause.strip_edges().is_empty():
		return "an unlock needs a cause"
	if cause.length() > MAX_CAUSE:
		return "the cause is longer than %d characters" % MAX_CAUSE
	if not _entries.has(id) and _entries.size() >= MAX_UNLOCKS:
		return "no room for more than %d unlocks" % MAX_UNLOCKS
	if not _entries.has(id) and _next_seq > MAX_SEQ:
		return "the unlock counter is full"
	return ""


func cause_of(id: StringName) -> String:
	return String((_entries.get(id, {}) as Dictionary).get("cause", ""))


func day_of(id: StringName) -> int:
	return int((_entries.get(id, {}) as Dictionary).get("day", -1))


func count() -> int:
	return _entries.size()


## Every open id, sorted.
func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _entries:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## The open ids in the order they were opened, newest last.
func in_order() -> Array[StringName]:
	var out: Array[StringName] = ids()
	out.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			return int(_entries[a]["seq"]) < int(_entries[b]["seq"])
	)
	return out


func clear() -> void:
	_entries.clear()
	_next_seq = 1


# --- saving -------------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {"entries": _entries.duplicate(true), "next_seq": _next_seq}


static func default_dict() -> Dictionary:
	return {"entries": {}, "next_seq": 1}


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["entries", "next_seq"],
		"fields":
		{
			"next_seq": {"type": "int", "min": 1, "max": MAX_SEQ + 1},
			"entries":
			{
				"type": "dict",
				"max": MAX_UNLOCKS,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["cause", "day", "seq"],
					"fields":
					{
						"cause": {"type": "string", "min": 1, "max": MAX_CAUSE},
						"day": {"type": "int", "min": 0, "max": 100000},
						"seq": {"type": "int", "min": 1, "max": MAX_SEQ},
					},
				},
			},
		},
	}


## Why `data` cannot be loaded, or "". Checks the shape, the ids and the order numbers.
func validate_dict(data: Variant) -> String:
	var problem := HllSchema.validate(data, schema(), "$.unlocks")
	if not problem.is_empty():
		return problem
	var entries: Dictionary = (data as Dictionary)["entries"]
	var next_seq := int((data as Dictionary)["next_seq"])
	var seen: Dictionary = {}
	for key: Variant in entries:
		if _id_pattern.search(String(key)) == null:
			return "$.unlocks.entries: '%s' is not an unlock id" % key
		var seq := int((entries[key] as Dictionary)["seq"])
		if seq >= next_seq or seen.has(seq):
			return "$.unlocks.entries.%s: bad order number" % key
		seen[seq] = true
	return ""


## Replaces the list with `data`. Returns "" or the problem; on a problem nothing changes.
func load_dict(data: Variant) -> String:
	var problem := validate_dict(data)
	if not problem.is_empty():
		return problem
	var source: Dictionary = data
	_entries = {}
	var entries: Dictionary = source["entries"]
	for key: Variant in entries:
		var item: Dictionary = entries[key]
		_entries[StringName(key)] = {
			"cause": String(item["cause"]), "day": int(item["day"]), "seq": int(item["seq"])
		}
	_next_seq = int(source["next_seq"])
	return ""
