class_name HllStageBook
extends RefCounted
## The `stages` campaign section (D158): what the host records about growing up and about the
## grown-ups of the past generation.
##
##   - baselines: each character's signals at the start of their stage (HllStageSignals), so
##     progress is measured inside the stage;
##   - earned: everything the campaign has earned toward growing up so far (HllStageEarning).
##     It only rises. `repeats` counts how often each thing was credited (the discount for
##     doing it again) and `observed` is what the last dawn saw;
##   - history: what each character did by trait and by verb, the record the next generation's
##     grown-ups are made from;
##   - elders: the grown-ups of the past generation (HllElder) and the season they have reached;
##   - seen: the lines already told, so a line is not repeated until its pool is used up.
##
## The section is saved by `to_dict` and read by `from_dict` after `problem_with` accepts it,
## like every other section. It holds no resource, upgrade, item or cosmetic.

enum Note { OK, UNKNOWN_ACTOR, UNKNOWN_VERB, FULL }

const SAVE_VERSION: int = 1
const MAX_ACTORS: int = 16
const MAX_ELDERS: int = 16
const MAX_SEEN: int = 512
const MAX_VERBS_PER_ACTOR: int = 64
const MAX_COUNT: int = 100000
const MAX_REPEATS: int = 1024
## Each time a thing is credited again it is worth this much of its last credit (D251).
const REPEAT_FACTOR: float = 0.6
## The least a repeat is ever worth, so doing the same thing is slow, not worthless.
const REPEAT_FLOOR: float = 0.03
## The first time a character uses one of their stage's own verbs is a milestone of that stage.
const VERB_MILESTONE: float = 1.0
## Every use of a stage verb is practice of it, worth less each time (REPEAT_FACTOR).
const VERB_PRACTICE: float = 0.5

var last_season: int = 0
## Everything earned since the campaign began, by signal. It never goes down.
var earned: HllStageSignals = HllStageSignals.new()
## "signal:key" -> how many times it was credited
var repeats: Dictionary = {}
## What the last dawn saw: {ready, milestones, memories: {id: last_used_day}}.
var observed: Dictionary = {"ready": true, "milestones": 0, "memories": {}}
## actor -> {"stage": int, "signals": {milestones, memories, story, mastery}}
var baselines: Dictionary = {}
## actor -> {"traits": {trait: count}, "verbs": {verb: count}}
var history: Dictionary = {}
## actor -> HllElder
var elders: Dictionary = {}
## line key -> day it was told
var seen: Dictionary = {}


## The signals at the start of the character's current stage. A stage with no record yet
## starts now: the first look records `now` and gains are measured from there.
func baseline_for(actor: StringName, stage: int, now: HllStageSignals) -> HllStageSignals:
	var entry: Dictionary = baselines.get(actor, {})
	if entry.is_empty() or int(entry["stage"]) != stage:
		enter_stage(actor, stage, now)
		return now
	return HllStageSignals.from_dict(entry["signals"])


## Earns `amount` toward the signal `name` for the thing named `key`. Each time the same thing is
## credited again it is worth REPEAT_FACTOR of the time before, down to REPEAT_FLOOR of the
## amount, so one repeated deed is slow and many different ones are fast. A thing the book
## has no room to count is worth the floor. Returns what was earned.
func credit(name: StringName, key: String, amount: float) -> float:
	var slot := "%s:%s" % [name, key]
	var times := int(repeats.get(slot, 0))
	var worth := amount * maxf(pow(REPEAT_FACTOR, float(times)), REPEAT_FLOOR)
	if repeats.has(slot) or repeats.size() < MAX_REPEATS:
		repeats[slot] = mini(times + 1, MAX_COUNT)
	else:
		worth = amount * REPEAT_FLOOR
	if not HllStageProfile.SIGNALS.has(name):
		return 0.0
	earned.set_value(name, minf(earned.value_of(name) + worth, float(MAX_COUNT)))
	return worth


## Records that `actor` starts `stage` with the given signals. False when the book is full of
## other characters.
func enter_stage(actor: StringName, stage: int, now: HllStageSignals) -> bool:
	if not baselines.has(actor) and baselines.size() >= MAX_ACTORS:
		return false
	baselines[actor] = {"stage": stage, "signals": now.to_dict()}
	return true


## Counts one use of a verb by a character at their own stage. A verb that is not one of the
## stage's verbs, or a character the legacy does not know, changes nothing.
func note_verb(
	catalogue: HllStageCatalogue, legacy: HllLegacy, actor: StringName, verb_id: StringName
) -> Note:
	if not legacy.stages.has(actor):
		return Note.UNKNOWN_ACTOR
	var profile := catalogue.at(legacy.stage_of(actor))
	if profile == null or not profile.has_verb(verb_id):
		return Note.UNKNOWN_VERB
	if not history.has(actor) and history.size() >= MAX_ACTORS:
		return Note.FULL
	var entry: Dictionary = history.get(actor, {"traits": {}, "verbs": {}})
	var verbs: Dictionary = entry["verbs"]
	if not verbs.has(String(verb_id)) and verbs.size() >= MAX_VERBS_PER_ACTOR:
		return Note.FULL
	var trait_id: String = profile.verb(verb_id)["trait"]
	var verb_key := String(verb_id)
	if int(verbs.get(verb_key, 0)) == 0:
		credit(&"milestones", "verb:%s:%s" % [profile.id, verb_id], VERB_MILESTONE)
	credit(&"mastery", "practice:%s:%s" % [profile.id, verb_id], VERB_PRACTICE)
	verbs[verb_key] = mini(int(verbs.get(verb_key, 0)) + 1, MAX_COUNT)
	var traits: Dictionary = entry["traits"]
	traits[trait_id] = mini(int(traits.get(trait_id, 0)) + 1, MAX_COUNT)
	history[actor] = entry
	return Note.OK


## The season the campaign is in: whole `season_days` spans of the day count.
static func season_of(day_index: int, config: HllElderConfig) -> int:
	return floori(float(maxi(day_index, 0)) / float(maxi(config.season_days, 1)))


## Moves the elders on to the season `state` is in. Safe to call any number of times in a day
## and to skip days: each elder's season count follows the campaign's, never beyond it.
func end_day(state: CampaignState, config: HllElderConfig) -> void:
	var season := season_of(state.day_index, config)
	if season <= last_season:
		return
	var passed := season - last_season
	for id: StringName in elders:
		var elder: HllElder = elders[id]
		elder.seasons = mini(elder.seasons + passed, HllElder.MAX_SEASONS)
	last_season = season


func elder(id: StringName) -> HllElder:
	return elders.get(id) as HllElder


## The elders sorted by id.
func elder_list() -> Array[HllElder]:
	var ids: Array = elders.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	var out: Array[HllElder] = []
	for id: StringName in ids:
		out.append(elders[id])
	return out


## The elders still present (presence above zero), sorted by id.
func active_elders(config: HllElderConfig) -> Array[HllElder]:
	var out: Array[HllElder] = []
	for item in elder_list():
		if item.is_active(config):
			out.append(item)
	return out


func has_seen(key: String) -> bool:
	return seen.has(key)


## Remembers a line as told. At the cap the oldest entry makes room.
func mark_seen(key: String, day: int) -> void:
	if not seen.has(key) and seen.size() >= MAX_SEEN:
		var oldest := ""
		for other: String in seen:
			if (
				oldest.is_empty()
				or int(seen[other]) < int(seen[oldest])
				or (int(seen[other]) == int(seen[oldest]) and other < oldest)
			):
				oldest = other
		seen.erase(oldest)
	seen[key] = day


func to_dict() -> Dictionary:
	var elder_table: Dictionary = {}
	for id: StringName in elders:
		elder_table[id] = (elders[id] as HllElder).to_dict()
	var history_table: Dictionary = {}
	for actor: StringName in history:
		history_table[actor] = (history[actor] as Dictionary).duplicate(true)
	return {
		"version": SAVE_VERSION,
		"last_season": last_season,
		"baselines": baselines.duplicate(true),
		"earned": earned.to_dict(),
		"repeats": repeats.duplicate(),
		"observed": observed.duplicate(true),
		"history": history_table,
		"elders": elder_table,
		"seen": seen.duplicate(),
	}


static func from_dict(raw: Dictionary) -> HllStageBook:
	var out := HllStageBook.new()
	out.last_season = int(raw["last_season"])
	for actor: Variant in raw["baselines"]:
		out.baselines[StringName(actor)] = (raw["baselines"][actor] as Dictionary).duplicate(true)
	# A section saved before earning existed has no totals: its baselines were in the old units,
	# so they start again, and the first dawn only looks (nothing is earned for the past).
	if raw.has("earned"):
		out.earned = HllStageSignals.from_dict(raw["earned"])
		out.repeats = (raw.get("repeats", {}) as Dictionary).duplicate()
		out.observed = (raw["observed"] as Dictionary).duplicate(true)
	else:
		out.baselines.clear()
		out.observed = {"ready": false, "milestones": 0, "memories": {}}
	for actor: Variant in raw["history"]:
		out.history[StringName(actor)] = (raw["history"][actor] as Dictionary).duplicate(true)
	for id: Variant in raw["elders"]:
		out.elders[StringName(id)] = HllElder.from_dict(StringName(id), raw["elders"][id])
	for key: Variant in raw["seen"]:
		out.seen[String(key)] = int(raw["seen"][key])
	return out


static func empty_dict() -> Dictionary:
	return HllStageBook.new().to_dict()


## "" or the first problem with a saved section: its shape, and that no baseline, history or
## elder exceeds the limits.
static func problem_with(raw: Dictionary) -> String:
	return HllSchema.validate(raw, schema())


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllStageProfile.ID_PATTERN}
	var count := {"type": "int", "min": 0, "max": MAX_COUNT}
	return {
		"type": "dict",
		"strict": true,
		"required": ["last_season", "baselines", "history", "elders", "seen"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"last_season": {"type": "int", "min": 0, "max": HllElder.MAX_SEASONS},
			"earned": HllStageSignals.schema(),
			"repeats": {"type": "dict", "max": MAX_REPEATS, "key_max": 128, "values": count},
			"observed":
			{
				"type": "dict",
				"strict": true,
				"required": ["ready", "milestones", "memories"],
				"fields":
				{
					"ready": {"type": "bool"},
					"milestones": {"type": "int", "min": 0, "max": MAX_COUNT},
					"memories":
					{
						"type": "dict",
						"max": HllMemoryBook.MAX_RECORDS,
						"key_max": 64,
						"values": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
					},
				},
			},
			"baselines":
			{
				"type": "dict",
				"max": MAX_ACTORS,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["stage", "signals"],
					"fields":
					{
						"stage": {"type": "int", "min": 0, "max": 32},
						"signals": HllStageSignals.schema(),
					},
				},
			},
			"history":
			{
				"type": "dict",
				"max": MAX_ACTORS,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["traits", "verbs"],
					"fields":
					{
						"traits": {"type": "dict", "max": 8, "key_max": 32, "values": count},
						"verbs":
						{
							"type": "dict",
							"max": MAX_VERBS_PER_ACTOR,
							"key_max": 32,
							"values": count,
						},
					},
				},
			},
			"elders":
			{
				"type": "dict",
				"max": MAX_ELDERS,
				"key_max": 64,
				"values": HllElder.schema(),
			},
			"seen":
			{
				"type": "dict",
				"max": MAX_SEEN,
				"key_max": 96,
				"values": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			},
		},
	}
