class_name HllSequenceHistory
extends RefCounted
## What fight sequences a save has played: the pattern keys it has seen (so a pattern is
## never dealt twice) and the last kinds played (so the same kind does not come back at
## once). Saved as the campaign section `sequences`. It is bounded: the oldest keys fall
## out first, so a very long save may meet a pattern again, but only after
## `MAX_SEEN` others.

const SECTION: StringName = &"sequences"
const SAVE_VERSION: int = 1
const MAX_SEEN: int = 2048
const MAX_RECENT: int = 8

## Pattern keys, oldest first.
var seen: Array[int] = []
## Kind ids, oldest first.
var recent: Array[StringName] = []

var _index: Dictionary = {}


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["version", "seen", "recent"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": SAVE_VERSION},
			"seen":
			{
				"type": "array",
				"max": MAX_SEEN,
				"items": {"type": "int", "min": 0, "max": 4294967295}
			},
			"recent":
			{
				"type": "array",
				"max": MAX_RECENT,
				"items": {"type": "string", "pattern": HllSequenceRegistry.ID_PATTERN},
			},
		},
	}


## The section of a new save.
static func default_section() -> Dictionary:
	return {"version": SAVE_VERSION, "seen": [], "recent": []}


## Reads a section. Anything that does not fit the schema gives an empty history, so a
## damaged save plays on with fresh patterns. `problem` (when given) gets the reason.
static func from_dict(data: Variant, problem: Array = []) -> HllSequenceHistory:
	var history := HllSequenceHistory.new()
	if not data is Dictionary:
		problem.append("the sequences section is not a dictionary")
		return history
	var why := HllSchema.validate(data, schema())
	if not why.is_empty():
		problem.append(why)
		return history
	for key: Variant in (data as Dictionary)["seen"]:
		history.mark_key(int(key))
	for kind: Variant in (data as Dictionary)["recent"]:
		history.note_kind(StringName(kind))
	return history


func to_dict() -> Dictionary:
	var kinds: Array = []
	for kind in recent:
		kinds.append(String(kind))
	return {"version": SAVE_VERSION, "seen": seen.duplicate(), "recent": kinds}


func has_seen(key: int) -> bool:
	return _index.has(key)


## Records a pattern key. Returns false when it was already known.
func mark_key(key: int) -> bool:
	if _index.has(key):
		return false
	_index[key] = true
	seen.append(key)
	if seen.size() > MAX_SEEN:
		_index.erase(seen.pop_front())
	return true


## Records that a kind was played.
func note_kind(kind: StringName) -> void:
	recent.append(kind)
	while recent.size() > MAX_RECENT:
		recent.pop_front()


func recent_kinds() -> Array[StringName]:
	return recent.duplicate()
