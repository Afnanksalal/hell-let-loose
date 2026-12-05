class_name HllItemUnlocks
extends RefCounted
## The item system's one view of unlocks (D143). It codes against the HllUnlocks interface
## of the world workstream: `is_unlocked(id) -> bool` and `grant(id, cause)`. A source with
## those two methods is used as it is; without one, the adapter keeps its own set of
## granted ids so items work, and are tested, before the world's discovery tree lands.
## An empty id is always unlocked.

const MAX_LOCAL: int = 512

var _source: Object = null
var _local: Dictionary = {}


## `source` is the campaign's HllUnlocks, or null for the local set.
func _init(source: Object = null) -> void:
	if source != null and source.has_method("is_unlocked") and source.has_method("grant"):
		_source = source


## True when ids come from the world's unlock list instead of the local set.
func uses_source() -> bool:
	return _source != null


func is_unlocked(id: StringName) -> bool:
	if id == &"":
		return true
	if _source != null:
		return bool(_source.call("is_unlocked", id))
	return _local.has(id)


## Grants an id and says why. Returns false for an id that is not valid or was already
## granted.
func grant(id: StringName, cause: String) -> bool:
	if RegEx.create_from_string(HllItemTables.ID_PATTERN).search(String(id)) == null:
		return false
	if is_unlocked(id):
		return false
	if _source != null:
		_source.call("grant", id, cause)
		return is_unlocked(id)
	if _local.size() >= MAX_LOCAL:
		return false
	_local[id] = cause
	return true


## The ids granted through this adapter's local set, sorted.
func local_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _local:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out
