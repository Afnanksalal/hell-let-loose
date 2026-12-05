class_name HllItemNovelty
extends RefCounted
## The item system's one view of the novelty history (D142). It codes against the
## HllNovelty interface of the variety workstream: `score(kind, key) -> float` (1.0 is
## never seen, lower is staler) and `mark(kind, key)`. A source with those methods is used
## as it is. Without one the adapter counts in a dictionary it is given (the item section's
## `seen` table, so the history is saved with the campaign): score is 1 / (1 + times seen).

var _source: Object = null
var _counts: Dictionary
var _max_keys: int


## `counts` is the table the local history is kept in; `max_keys` caps its size.
func _init(counts: Dictionary = {}, source: Object = null, max_keys: int = 1024) -> void:
	_counts = counts
	_max_keys = max_keys
	if source != null and source.has_method("score") and source.has_method("mark"):
		_source = source


func uses_source() -> bool:
	return _source != null


## How fresh a pick is, 0.0 to 1.0.
func score(kind: StringName, key: String) -> float:
	if _source != null:
		var value: Variant = _source.call("score", kind, key)
		if value is float or value is int:
			return clampf(float(value), 0.0, 1.0)
		return 1.0
	return 1.0 / (1.0 + float(int(_counts.get(_slot(kind, key), 0))))


## Remembers that a pick was used. A full local table ignores new keys.
func mark(kind: StringName, key: String) -> void:
	if _source != null:
		_source.call("mark", kind, key)
		return
	var slot := _slot(kind, key)
	if _counts.has(slot):
		_counts[slot] = int(_counts[slot]) + 1
	elif _counts.size() < _max_keys:
		_counts[slot] = 1


static func _slot(kind: StringName, key: String) -> String:
	return "%s:%s" % [kind, key]
