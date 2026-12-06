class_name HllStoryContract
extends RefCounted
## The rules authored story must keep: which qualities exist and what they may hold,
## which flags can never be true together, which facts the rest of the game writes,
## and which episodes must always be able to finish.
##
## Authored content is checked against this by HllStoryValidator before it ships, and
## a live campaign is checked by `state_problems`. Adding a quality to a storylet means
## declaring it here first.

## Yes/no qualities the story reads or writes.
const FLAGS: Array[StringName] = [
	&"vase_broken",
	&"has_flashlight",
	&"dog_friend",
	&"night_opened",
	&"night_dog_helped",
	&"night_clue_read",
	&"night_won",
	&"night_lost",
	&"bedtime_caught",
	&"away_dog",
	&"away_mom",
	&"away_dad",
	&"ep1_started",
	&"ep1_trail",
	&"ep1_hidden",
	&"ep1_gifted",
	&"ep1_done",
]

## Numbers with the range every write stays inside.
const COUNTERS: Dictionary = {
	&"suspicion": [0, 100],
	&"cookies_eaten": [0, 99],
	&"clue_count": [0, 99],
	&"haunt_level": [0, 9],
	## Set to 1 by the day's plan (HllWorldFront) when it has an incident, a visitor, weather.
	&"plan_incident": [0, 1],
	&"plan_has_visitor": [0, 1],
	&"plan_weather": [0, 1],
}

## Qualities that hold one of a fixed set of ids (unset until written).
const ENUMS: Dictionary = {
	&"night_enemy": [&"sock_monster", &"haunted_mobile"],
	&"ep1_outcome": [&"triumph", &"defeat", &"caught", &"slept"],
	&"ep1_aftermath": [&"proud", &"wary", &"sleepy"],
}

## Flags that must never be true together.
const EXCLUSIVE: Array = [
	[&"night_won", &"night_lost"],
	[&"bedtime_caught", &"night_opened"],
]

## Flags the rest of the game can already have set when a day starts (house play, the
## party roster). The validator tries every combination of the ones the story reads.
const EXTERNAL: Array[StringName] = [
	&"vase_broken",
	&"has_flashlight",
	&"dog_friend",
	&"away_dog",
	&"away_mom",
	&"away_dad",
]

## Results only the game writes (the sunset escape and the battle). A storylet may clear
## them at dawn and read them, but never sets one.
const GAME_RESULTS: Array[StringName] = [&"night_won", &"night_lost", &"bedtime_caught"]

## Who can take part in a storylet. A participant is away while its `away_` flag is set.
const PARTICIPANTS: Array[StringName] = [&"dog", &"mom", &"dad"]

## Episodes that must always be able to finish: `started` and `done` are flags, and in
## every state where the episode runs but is not done, a storylet that sets `done` must
## be eligible in `close_phase` using flags alone (no counter has to cooperate).
const EPISODES: Array = [
	{
		"started": &"ep1_started",
		"done": &"ep1_done",
		"objective": &"ep1_find_source",
		"close_phase": Phase.Id.DAWN,
	},
]


static func is_flag(quality: StringName) -> bool:
	return FLAGS.has(quality)


static func is_counter(quality: StringName) -> bool:
	return COUNTERS.has(quality)


static func is_enum(quality: StringName) -> bool:
	return ENUMS.has(quality)


static func is_declared(quality: StringName) -> bool:
	return (
		quality == HllStorylet.DAY_QUALITY
		or is_flag(quality)
		or is_counter(quality)
		or is_enum(quality)
	)


## The group a flag belongs to, as the other members; empty when it has none.
static func rivals_of(flag: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for group: Array in EXCLUSIVE:
		if group.has(flag):
			for other: StringName in group:
				if other != flag:
					out.append(other)
	return out


## What is wrong with a campaign right now. Empty when the state is consistent.
static func state_problems(state: CampaignState) -> Array[String]:
	var out: Array[String] = []
	for group: Array in EXCLUSIVE:
		var held: Array[String] = []
		for flag: StringName in group:
			if state.has_flag(flag):
				held.append(String(flag))
		if held.size() > 1:
			out.append("flags %s are true together" % ", ".join(held))
	for quality: StringName in COUNTERS:
		if not state.qualities.has(quality):
			continue
		var value: Variant = state.qualities[quality]
		var bounds: Array = COUNTERS[quality]
		if (
			not (value is int or value is float)
			or float(value) < float(bounds[0])
			or float(value) > float(bounds[1])
		):
			out.append("%s is outside %s..%s" % [quality, bounds[0], bounds[1]])
	for quality: StringName in ENUMS:
		if not state.qualities.has(quality):
			continue
		var held: Variant = state.qualities[quality]
		if (
			not (held is String or held is StringName)
			or not (ENUMS[quality] as Array).has(StringName(held))
		):
			out.append("%s holds '%s'" % [quality, held])
	return out
