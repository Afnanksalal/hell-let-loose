class_name HllNoveltyPort
extends RefCounted
## The world's adapter to the novelty history (D192). The shared interface is
## `HllNovelty.score(kind, key) -> float` and `HllNovelty.mark(kind, key)`. When a
## backend with those two methods is set, every call goes to it. Without one, the port
## keeps its own counts and the world saves them in its section, so the generators
## work and stay deterministic either way.
##
## A fresh pick scores 1.0 and the score falls as the pick is used.

const MAX_KEYS: int = 2048
const MAX_KEY: int = 120

var backend: Object = null

## "kind|key" -> times marked
var _counts: Dictionary = {}


func uses_backend() -> bool:
	return (
		backend != null
		and is_instance_valid(backend)
		and backend.has_method("score")
		and backend.has_method("mark")
	)


## 1.0 for something never used, then 1 / (1 + uses).
func score(kind: StringName, key: String) -> float:
	if uses_backend():
		return clampf(float(backend.call("score", kind, key)), 0.0, 1.0)
	return 1.0 / (1.0 + float(count_of(kind, key)))


func mark(kind: StringName, key: String) -> void:
	if uses_backend():
		backend.call("mark", kind, key)
		return
	var slot := _slot(kind, key)
	if not _counts.has(slot) and _counts.size() >= MAX_KEYS:
		_evict()
	_counts[slot] = mini(int(_counts.get(slot, 0)) + 1, 1000000)


func count_of(kind: StringName, key: String) -> int:
	return int(_counts.get(_slot(kind, key), 0))


func size() -> int:
	return _counts.size()


func to_dict() -> Dictionary:
	return _counts.duplicate()


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"max": MAX_KEYS,
		"key_max": MAX_KEY,
		"values": {"type": "int", "min": 1, "max": 1000000},
	}


## Replaces the counts with `data`. Returns "" or the problem; on a problem nothing changes.
func load_dict(data: Variant) -> String:
	var problem := HllSchema.validate(data, schema(), "$.novelty")
	if not problem.is_empty():
		return problem
	_counts = {}
	for key: Variant in data:
		_counts[String(key)] = int(data[key])
	return ""


## Drops the least used key, the smallest name first among equals.
func _evict() -> void:
	var worst: String = ""
	var worst_count: int = -1
	for slot: String in _counts:
		var uses := int(_counts[slot])
		if worst_count < 0 or uses < worst_count or (uses == worst_count and slot < worst):
			worst = slot
			worst_count = uses
	_counts.erase(worst)


static func _slot(kind: StringName, key: String) -> String:
	return ("%s|%s" % [kind, key]).left(MAX_KEY)
