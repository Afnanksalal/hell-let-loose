class_name HllWorldSections
extends RefCounted
## The campaign sections the world layer adds to a save (D210): `variety` (the novelty
## history and running gags), `world` (unlocks, discovery, the day plans already used and
## the world's memory) and `reputation` (what the party did, for the ending). They are
## kept apart from the older sections so the save codec adds them in one place: a schema
## entry, the defaults a version 4 save gets in its migration, and the checkpoint field.

const KEYS: Array[String] = ["variety", "world", "reputation"]


## What a campaign that has not played yet holds, plain data.
static func defaults() -> Dictionary:
	return {
		"variety": HllVariety.default_section(),
		"world": HllWorld.default_section(),
		"reputation": HllReputation.default_dict(),
	}


## The schema of each section, keyed by section name.
static func specs() -> Dictionary:
	return {
		"variety": HllVariety.schema(),
		"world": HllWorld.schema(),
		"reputation": HllReputation.schema(),
	}


## The schema of the three sections together, as a replicated domain and a checkpoint
## carry them.
static func state_spec() -> Dictionary:
	return {"type": "dict", "strict": true, "required": KEYS, "fields": specs()}


## The sections of a payload that passed its schema, as plain data.
static func of_payload(payload: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in KEYS:
		out[key] = payload[key]
	return out


## `payload` with the sections it lacks filled with defaults. Sections it has are kept.
static func fill(payload: Dictionary) -> Dictionary:
	var base := defaults()
	for key in KEYS:
		if not payload.has(key):
			payload[key] = base[key]
	return payload


## The sections of the next generation, from the finished game's payload (plain data). The
## novelty history carries on, so nothing the party has heard is repeated. The world ends its
## generation (neighbours cool and age, the house keeps its marks and heirlooms, today's plan
## is dropped) and its used day plans stay. The reputation starts again.
static func next_generation(old: Dictionary) -> Dictionary:
	var kept := HllWorld.from_dict(HllContent.shared(), old["world"])
	var problem := kept.end_generation() if kept.load_error.is_empty() else kept.load_error
	return {
		"variety": old["variety"].duplicate(true),
		"world": HllSaveCodec.plain_data(kept.to_dict()) if problem.is_empty() else old["world"],
		"reputation": HllReputation.default_dict(),
	}


## The unlock list of a replicated or checkpointed world state ({variety, world, reputation}),
## for a client that gates what it shows by unlock id. A state that does not fit gives an
## empty list.
static func unlocks_of(state: Dictionary) -> HllUnlocks:
	var out := HllUnlocks.new()
	var section: Variant = state.get("world")
	if section is Dictionary and (section as Dictionary).has("unlocks"):
		out.load_dict((section as Dictionary)["unlocks"])
	return out
