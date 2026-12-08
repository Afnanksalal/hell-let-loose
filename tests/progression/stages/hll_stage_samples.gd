class_name HllStageSamples
extends RefCounted
## Shared builders for the life-stage tests.


static func catalogue() -> HllStageCatalogue:
	return HllStageCatalogue.load_default()


static func elders() -> HllElderConfig:
	return HllElderConfig.load_default()


## A character `actor` at `stage`, since `day`.
static func legacy_at(actor: StringName, stage: int, day: int = 0) -> HllLegacy:
	var legacy := HllLegacy.new()
	legacy.register_actor(actor, day)
	legacy.stages[actor] = {"stage": stage, "since_day": day}
	return legacy


static func signals(
	milestones: float, memories: float, story: float, mastery: float
) -> HllStageSignals:
	var out := HllStageSignals.new()
	out.milestones = milestones
	out.memories = memories
	out.story = story
	out.mastery = mastery
	return out


## Signals that fully meet every target of `profile`, on top of `base`.
static func full_gain(profile: HllStageProfile, base: HllStageSignals) -> HllStageSignals:
	return signals(
		base.milestones + float(profile.targets[&"milestones"]),
		base.memories + float(profile.targets[&"memories"]),
		base.story + float(profile.targets[&"story"]),
		base.mastery + float(profile.targets[&"mastery"])
	)


## Sets the `arc_<id>` flags of the first `count` arcs of the profile.
static func finish_arcs(profile: HllStageProfile, state: CampaignState, count: int) -> void:
	for i in mini(count, profile.arcs.size()):
		state.set_q(StringName("arc_" + String(profile.arcs[i]["id"])), true)


## The finished payload of the first generation with `book` history for ana and bea, both adults.
static func finished_payload_with(actors: Array[StringName]) -> Dictionary:
	var payload := HllProgressionSamples.finished_payload()
	var legacy := HllLegacy.from_dict(payload["legacy"])
	for actor in actors:
		legacy.register_actor(actor, 0)
		legacy.stages[actor] = {"stage": 4, "since_day": 5}
	payload["legacy"] = legacy.to_dict()
	return payload
