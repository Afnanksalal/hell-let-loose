class_name HllBossNovelty
extends RefCounted
## The boss module's view of the novelty history (the `HllNovelty` interface:
## `score(kind, key) -> float` and `mark(kind, key)`). When the variety engine is
## connected, `source` is its object and every call goes to it. Until then the adapter
## keeps its own counts in HllBossMemory, so a save still remembers what it has seen.
##
## A score is 1.0 for something never picked and falls toward 0.0 with each pick.

var memory: HllBossMemory = null
var source: Object = null


static func local(for_memory: HllBossMemory) -> HllBossNovelty:
	var adapter := HllBossNovelty.new()
	adapter.memory = for_memory
	return adapter


static func with_source(for_memory: HllBossMemory, novelty_source: Object) -> HllBossNovelty:
	var adapter := HllBossNovelty.local(for_memory)
	if (
		novelty_source != null
		and novelty_source.has_method(&"score")
		and novelty_source.has_method(&"mark")
	):
		adapter.source = novelty_source
	return adapter


func score(kind: StringName, key: StringName) -> float:
	if source != null:
		return clampf(float(source.call(&"score", kind, key)), 0.0, 1.0)
	return 1.0 / (1.0 + float(memory.novelty_count(kind, key)))


func mark(kind: StringName, key: StringName) -> void:
	if source != null:
		source.call(&"mark", kind, key)
	else:
		memory.record_novelty(kind, key)
