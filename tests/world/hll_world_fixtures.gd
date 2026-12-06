class_name HllWorldFixtures
extends RefCounted
## Shared set-up for the world tests: the shipped registry, loaded once, and small
## helpers for round trips through the real save text.

static var _registry: HllRegistry = null


static func registry() -> HllRegistry:
	if _registry == null:
		_registry = HllContent.load_all()
	return _registry


static func world(p_seed: int = 7) -> HllWorld:
	return HllWorld.new(registry(), p_seed)


## What a section looks like after it has been written to a save and read back: plain
## text, JSON numbers, then whole numbers restored.
static func through_save_text(section: Dictionary) -> Dictionary:
	var text := JSON.stringify(HllSaveCodec.plain_data(section))
	var parsed: Variant = JSON.parse_string(text)
	return HllSaveCodec.revive(parsed)


## The ids of a plan's parts as one sorted list, for comparing days.
static func part_ids(plan: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for field in ["weather", "parent_mood", "schedule", "special_event", "holiday"]:
		if not String(plan.get(field, "")).is_empty():
			out.append(String(plan[field]))
	for field in ["visitors", "house_changes", "modifiers"]:
		for id: Variant in plan[field]:
			out.append(String(id))
	out.sort()
	return out
