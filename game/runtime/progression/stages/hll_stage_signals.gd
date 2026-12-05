class_name HllStageSignals
extends RefCounted
## The four things that show how much a character has lived through (D151): story
## milestones, memories that are still recalled, story choices remembered and mastery of
## skills and habits. The numbers only ever come from the host's own records. A stage keeps
## the numbers it started with, so progress is measured inside the stage, not since birth.

var milestones: float = 0.0
var memories: float = 0.0
var story: float = 0.0
var mastery: float = 0.0


## Reads the campaign: `book` may be null, which counts as no memories.
static func from_campaign(state: CampaignState, book: HllMemoryBook) -> HllStageSignals:
	var out := HllStageSignals.new()
	out.milestones = float(HllAgeRules.count_milestones(state))
	if book == null:
		return out
	var ids: Array = book.records.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for id: StringName in ids:
		var record: Dictionary = book.records[id]
		var strength := book.strength_of(id)
		var kind := StringName(record["kind"] as String)
		if strength >= book.rules.cite_strength:
			out.memories += 1.0
		if kind == &"story" and strength > 0.0:
			out.story += 1.0
		if kind == &"skill" or kind == &"habit":
			out.mastery += strength
	return out


func value_of(name: StringName) -> float:
	match name:
		&"milestones":
			return milestones
		&"memories":
			return memories
		&"story":
			return story
		&"mastery":
			return mastery
	return 0.0


## What was gained since `baseline`; never below zero, so a fading memory cannot cost progress.
func gained_since(baseline: HllStageSignals) -> HllStageSignals:
	var out := HllStageSignals.new()
	out.milestones = maxf(milestones - baseline.milestones, 0.0)
	out.memories = maxf(memories - baseline.memories, 0.0)
	out.story = maxf(story - baseline.story, 0.0)
	out.mastery = maxf(mastery - baseline.mastery, 0.0)
	return out


func to_dict() -> Dictionary:
	return {"milestones": milestones, "memories": memories, "story": story, "mastery": mastery}


static func from_dict(raw: Dictionary) -> HllStageSignals:
	var out := HllStageSignals.new()
	out.milestones = float(raw["milestones"])
	out.memories = float(raw["memories"])
	out.story = float(raw["story"])
	out.mastery = float(raw["mastery"])
	return out


static func schema() -> Dictionary:
	var count := {"type": "number", "min": 0.0, "max": 100000.0}
	return {
		"type": "dict",
		"strict": true,
		"required": ["milestones", "memories", "story", "mastery"],
		"fields": {"milestones": count, "memories": count, "story": count, "mastery": count},
	}
