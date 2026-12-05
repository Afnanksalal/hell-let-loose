class_name HllBossUnlocks
extends RefCounted
## The boss module's view of the discovery tree (the `HllUnlocks` interface:
## `is_unlocked(id)` and `grant(id, cause)`). With the world engine connected,
## `source` is its object. Until then the adapter keeps a local list in
## HllBossMemory. An empty id is always unlocked: content without a gate is open.

var memory: HllBossMemory = null
var source: Object = null


static func local(for_memory: HllBossMemory) -> HllBossUnlocks:
	var adapter := HllBossUnlocks.new()
	adapter.memory = for_memory
	return adapter


static func with_source(for_memory: HllBossMemory, unlocks_source: Object) -> HllBossUnlocks:
	var adapter := HllBossUnlocks.local(for_memory)
	if (
		unlocks_source != null
		and unlocks_source.has_method(&"is_unlocked")
		and unlocks_source.has_method(&"grant")
	):
		adapter.source = unlocks_source
	return adapter


func is_unlocked(unlock_id: StringName) -> bool:
	if unlock_id == &"":
		return true
	if source != null:
		return bool(source.call(&"is_unlocked", unlock_id))
	return memory.unlocks.has(String(unlock_id))


## Records a discovery. A repeated grant keeps the first cause.
func grant(unlock_id: StringName, cause: StringName) -> void:
	if unlock_id == &"" or is_unlocked(unlock_id):
		return
	if source != null:
		source.call(&"grant", unlock_id, cause)
	elif memory.unlocks.size() < HllBossMemory.MAX_ENTRIES:
		memory.unlocks[String(unlock_id)] = String(cause)
