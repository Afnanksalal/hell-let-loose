class_name HllVarietyValidator
extends RefCounted
## Checks the line packs as a set: every speaker has a pack with enough to say, and every
## placeholder any line uses has generic words in the lexicon, so no slot can be empty.

const MIN_CORES: int = 8
const MIN_EDGES: int = 2
const MIN_GENERIC_WORDS: int = 3


## The problems of the line packs in `registry`, sorted. Empty when they are consistent.
static func validate(registry: HllRegistry) -> Array[String]:
	var out: Array[String] = []
	var needed: Array[StringName] = HllVariety.SPEAKERS.duplicate()
	needed.append(HllVariety.LEXICON)
	for id in needed:
		if not registry.has(HllContent.KIND_LINE_PACK, id):
			out.append("linepack '%s': is missing" % id)
	var used_slots: Dictionary = {}
	var generic: Dictionary = {}
	for id in registry.ids(HllContent.KIND_LINE_PACK):
		var pack := registry.get_resource(HllContent.KIND_LINE_PACK, id) as HllLinePack
		out.append_array(pack.problems())
		var counts: Dictionary = {"core": 0, "open": 0, "close": 0}
		for fragment in pack.fragments:
			var role := String(fragment.get("role", ""))
			if counts.has(role):
				counts[role] = int(counts[role]) + 1
			if role == HllLinePack.ROLE_SLOT:
				if not fragment.has("key") and not fragment.has("event"):
					var slot := String(fragment.get("slot", ""))
					generic[slot] = int(generic.get(slot, 0)) + 1
			else:
				for name in HllLinePack.slots_in(String(fragment.get("text", ""))):
					used_slots["name" if name == "other" else name] = true
		if HllVariety.SPEAKERS.has(id):
			if int(counts["core"]) < MIN_CORES:
				out.append("linepack '%s': needs at least %d core fragments" % [id, MIN_CORES])
			if int(counts["open"]) < MIN_EDGES or int(counts["close"]) < MIN_EDGES:
				out.append("linepack '%s': needs at least %d openers and closers" % [id, MIN_EDGES])
	for slot: String in used_slots:
		if HllLinePack.SLOTS.has(slot) and int(generic.get(slot, 0)) < MIN_GENERIC_WORDS:
			out.append(
				"lexicon: slot '%s' needs at least %d generic words" % [slot, MIN_GENERIC_WORDS]
			)
	out.sort()
	return out
