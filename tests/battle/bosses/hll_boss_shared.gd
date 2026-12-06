class_name HllBossShared
extends RefCounted
## Test support: one campaign's shared novelty history and unlock list per boss memory, the way
## the live game hands the variety's HllNovelty and the world's HllUnlocks to every boss fight
## (D231). Asking twice with the same memory gives the same objects, so a test can open a gate
## or wear a part out and see the next fight of that campaign react.

static var _by_memory: Dictionary = {}


static func novelty(memory: HllBossMemory) -> HllNovelty:
	return _shared(memory)[0]


static func unlocks(memory: HllBossMemory) -> HllUnlocks:
	return _shared(memory)[1]


static func _shared(memory: HllBossMemory) -> Array:
	var id := memory.get_instance_id()
	var held: Variant = _by_memory.get(id)
	if held is Array and (held[0] as WeakRef).get_ref() == memory:
		return [held[1], held[2]]
	var fresh := [weakref(memory), HllNovelty.new(), HllUnlocks.new()]
	_by_memory[id] = fresh
	return [fresh[1], fresh[2]]
