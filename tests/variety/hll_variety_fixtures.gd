class_name HllVarietyFixtures
extends RefCounted
## Small hand-made line packs, so a test controls exactly what the grammar can say.


static func fragment(
	id: String, role: String, text: String, extra: Dictionary = {}, tone: String = "dry"
) -> Dictionary:
	var out: Dictionary = {"id": id, "role": role, "tone": tone, "text": text}
	out.merge(extra)
	return out


static func pack(id: StringName, fragments: Array[Dictionary]) -> HllLinePack:
	var made := HllLinePack.new()
	made.id = id
	made.label = String(id).capitalize()
	made.fragments = fragments
	return made


## A registry that holds only the given packs.
static func registry(packs: Array[HllLinePack]) -> HllRegistry:
	var out := HllContent.declare()
	for made in packs:
		out.add(HllContent.KIND_LINE_PACK, made)
	return out


## A speaker with `cores` cores, `edges` openers and `edges` closers and no slots, so it can
## say exactly cores * (edges + 1) * (edges + 1) different lines.
static func plain_speaker(id: StringName, cores: int, edges: int) -> HllLinePack:
	var list: Array[Dictionary] = []
	for i in cores:
		list.append(fragment("c%d" % i, "core", "Core number %d happened." % i))
	for i in edges:
		list.append(fragment("o%d" % i, "open", "Opener %d." % i))
		list.append(fragment("e%d" % i, "close", "Closer %d." % i))
	return pack(id, list)


## A lexicon with `generic` plain words for every slot and optional extra words.
static func lexicon(generic: int, extra: Array[Dictionary] = []) -> HllLinePack:
	var list: Array[Dictionary] = []
	for slot in HllLinePack.SLOTS:
		for i in generic:
			list.append(fragment("%s_%d" % [slot, i], "slot", "%s%d" % [slot, i], {"slot": slot}))
	list.append_array(extra)
	return pack(HllVariety.LEXICON, list)


static func state(day: int = 0, seed_value: int = 7) -> CampaignState:
	var made := CampaignState.new()
	made.rng_seed = seed_value
	made.day_index = day
	return made
