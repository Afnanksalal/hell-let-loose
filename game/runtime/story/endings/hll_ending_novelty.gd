class_name HllEndingNovelty
extends RefCounted
## The novelty interface the composer reads, shaped like the shared `HllNovelty`
## (`score(kind, key) -> float`, `mark(kind, key)`). This class keeps its own history so
## the endings work before the shared variety engine exists. `bridge` forwards to any
## object with those two methods (the shared HllNovelty) instead.
##
## Score: 1.0 for a key never marked, then 1 / (1 + times marked). The composer only picks
## among the best-scored candidates, so the least-seen piece always plays next.

const MAX_KEYS: int = 4096

var _target: Object = null
## "<kind>/<key>" -> times marked
var _seen: Dictionary = {}


## A novelty source that forwards to `target`. A target without both methods is ignored
## and the local history is used.
static func bridge(target: Object) -> HllEndingNovelty:
	var out := HllEndingNovelty.new()
	if target != null and target.has_method("score") and target.has_method("mark"):
		out._target = target
	return out


func is_bridged() -> bool:
	return _target != null


func score(kind: StringName, key: StringName) -> float:
	if _target != null:
		return clampf(float(_target.call("score", kind, key)), 0.0, 1.0)
	return 1.0 / (1.0 + float(_seen.get(_slot(kind, key), 0)))


func mark(kind: StringName, key: StringName) -> void:
	if _target != null:
		_target.call("mark", kind, key)
		return
	var slot := _slot(kind, key)
	if not _seen.has(slot) and _seen.size() >= MAX_KEYS:
		return
	_seen[slot] = int(_seen.get(slot, 0)) + 1


static func _slot(kind: StringName, key: StringName) -> String:
	return "%s/%s" % [kind, key]
