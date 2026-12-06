class_name HllLifeEffects
extends RefCounted
## What the life stage and the elders do to the day (D225). The household rules of a stage
## (`HllStageProfile.household_rules`, each with a cause, a duration and a counterplay) and the
## help of the elders who are still present (`HllStageParty.elder_help`) become a handful of
## numbers the household and the battle engines read:
##
##   suspicion_scale   how much a noticed act raises suspicion (1 = as before),
##   tier_shift        0 or 1 tier closer in the parent's eyes,
##   cry_scale         how loud a cry is,
##   calm_scale        how fast suspicion eases when the baby is comforted,
##   bomb_damage       damage the diaper bombs do to the enemy at the start of a round,
##   out_scale         how much damage the babies deal (a distraction lowers it),
##   heal_share        the share of its health an elder's help gives each fighter per round.
##
## A rule starts when its trigger holds (data: `life_effects.json`): at dawn the day's verbs
## decide which rules start, and a started rule lasts its `duration_days`. The only state is in
## the campaign's own qualities (`life_day_<verb>`, `life_until_<rule>`), which are saved with
## it, so a load or a replay gives the same numbers. A rule's effect quality is also written as
## `life_<quality>` for the story and other systems to read. Everything is deterministic.

const PATH: String = "res://game/data/aging/life_effects.json"
const TALLY_PREFIX: String = "life_day_"
const UNTIL_PREFIX: String = "life_until_"
const QUALITY_PREFIX: String = "life_"
const MAX_COUNT: int = 999
const QUALITY_PATTERN: String = "^[a-z][a-z0-9_]{0,31}$"
const KINDS: Array[StringName] = [
	&"always", &"verb_at_least", &"verb_missing", &"every_days", &"flag"
]
const STATS: Array[StringName] = [
	&"suspicion_scale", &"tier_shift", &"cry_scale", &"bomb_damage", &"out_scale"
]

var problems: Array[String] = []
## The rules in force today: {id, stage, quality, delta, cause, counterplay, text}.
var active: Array[Dictionary] = []
var elder_help: float = 0.0
var suspicion_scale: float = 1.0
var tier_shift: int = 0
var cry_scale: float = 1.0
var calm_scale: float = 1.0
var bomb_damage: int = 0
var out_scale: float = 1.0
var heal_share: float = 0.0

var _triggers: Dictionary = {}
var _stats: Dictionary = {}
var _stage_verbs: Dictionary = {}
var _limits: Dictionary = {}
var _elder: Dictionary = {}


static func load_default() -> HllLifeEffects:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllLifeEffects.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	return from_dict(HllSaveCodec.revive(json.data) as Dictionary)


static func from_dict(raw: Dictionary) -> HllLifeEffects:
	var out := HllLifeEffects.new()
	out._load(raw)
	return out


func is_valid() -> bool:
	return problems.is_empty()


## The problems of the data against the stage catalogue: every household rule has a trigger
## and every trigger names a rule, a household verb and a flag-like id.
func problems_with(catalogue: HllStageCatalogue) -> Array[String]:
	var out: Array[String] = problems.duplicate()
	var rule_ids: Dictionary = {}
	for i in catalogue.count():
		for rule: Dictionary in catalogue.at(i).household_rules:
			var id := String(rule["id"])
			rule_ids[id] = true
			if not _triggers.has(id):
				out.append("household rule %s has no trigger" % id)
			var quality := String((rule["effect"] as Dictionary)["quality"])
			if RegEx.create_from_string(QUALITY_PATTERN).search(quality) == null:
				out.append("household rule %s: bad quality %s" % [id, quality])
	for id: String in _triggers:
		if not rule_ids.has(id):
			out.append("trigger %s names no household rule" % id)
	for household_verb: String in _stage_verbs:
		if not HllHouseholdState.VERBS.has(StringName(household_verb)):
			out.append("%s is not a household verb" % household_verb)
		for stage_id: String in _stage_verbs[household_verb]:
			var profile := catalogue.by_id(StringName(stage_id))
			var verb := StringName(String(_stage_verbs[household_verb][stage_id]))
			if profile == null or not profile.has_verb(verb):
				out.append("%s at %s counts as no stage verb" % [household_verb, stage_id])
	return out


# --- the day's verbs --------------------------------------------------------------


## The stage verb a household verb counts as for a character of stage_id, or &"" when the
## household verb tells nothing about the character's life stage.
func stage_verb(household_verb: StringName, stage_id: StringName) -> StringName:
	var row: Dictionary = _stage_verbs.get(String(household_verb), {})
	return StringName(String(row.get(String(stage_id), "")))


## A household verb the host accepted counts toward today's tally.
static func note_verb(state: CampaignState, verb: StringName) -> void:
	var key := StringName(TALLY_PREFIX + String(verb))
	state.set_q(key, mini(int(state.get_q(key, 0)) + 1, MAX_COUNT))


## The day `state.day_index` is over: the verbs of the day start the rules whose trigger they
## meet, each for its duration, and the tally is cleared.
func end_day(state: CampaignState, catalogue: HllStageCatalogue, stage: int) -> void:
	var profile := catalogue.at(stage)
	if profile != null:
		for rule: Dictionary in profile.household_rules:
			var id := StringName(rule["id"] as String)
			var trigger := _trigger_of(id)
			if _kind_of(trigger) == &"always":
				continue
			if _holds(trigger, state, state.day_index):
				var days := maxi(int(rule["duration_days"]), 1)
				state.set_q(StringName(UNTIL_PREFIX + String(id)), state.day_index + days)
	for key: StringName in state.qualities.keys():
		if String(key).begins_with(TALLY_PREFIX):
			state.qualities.erase(key)


## Works out the rules in force on `day` for a scene whose youngest member is `profile`, with
## the help of the present elders (0..1), and writes the `life_<quality>` qualities.
func refresh(
	state: CampaignState, catalogue: HllStageCatalogue, scene_stage: int, help: float, day: int
) -> void:
	active.clear()
	var raw: Dictionary = {}
	var profile := catalogue.at(scene_stage)
	if profile != null:
		for rule: Dictionary in profile.household_rules:
			var id := StringName(rule["id"] as String)
			if not _in_force(id, state, day):
				continue
			var effect: Dictionary = rule["effect"]
			(
				active
				. append(
					{
						"id": id,
						"stage": profile.id,
						"quality": StringName(effect["quality"] as String),
						"delta": int(effect["delta"]),
						"cause": String(rule["cause"]),
						"counterplay": String(rule["counterplay"]),
						"text": String(rule["text"]),
					}
				)
			)
			var stat: Dictionary = _stats.get(String(effect["quality"]), {})
			if not stat.is_empty():
				var name := String(stat["stat"])
				raw[name] = (
					float(raw.get(name, 0.0)) + float(stat["per_delta"]) * float(effect["delta"])
				)
	elder_help = clampf(help, 0.0, 1.0)
	_set_stats(raw)
	_write_qualities(state, catalogue)


## What a player may read of the rules in force: one line each, with cause and counterplay.
func explain() -> Array[String]:
	var out: Array[String] = []
	for rule in active:
		out.append("%s (%s) Counter: %s" % [rule["text"], rule["cause"], rule["counterplay"]])
	return out


func _in_force(id: StringName, state: CampaignState, day: int) -> bool:
	var trigger := _trigger_of(id)
	if trigger.is_empty():
		return false
	if _kind_of(trigger) == &"always":
		return true
	return int(state.get_q(StringName(UNTIL_PREFIX + String(id)), -1)) >= day


func _trigger_of(id: StringName) -> Dictionary:
	return _triggers.get(String(id), {})


func _kind_of(trigger: Dictionary) -> StringName:
	return StringName(String(trigger.get("kind", "")))


func _holds(trigger: Dictionary, state: CampaignState, day: int) -> bool:
	match _kind_of(trigger):
		&"verb_at_least":
			var key := StringName(TALLY_PREFIX + String(trigger["verb"]))
			return int(state.get_q(key, 0)) >= int(trigger["count"])
		&"verb_missing":
			return int(state.get_q(StringName(TALLY_PREFIX + String(trigger["verb"])), 0)) == 0
		&"every_days":
			return day % int(trigger["every"]) < int(trigger["span"])
		&"flag":
			return state.has_flag(StringName(String(trigger["flag"])))
	return false


func _set_stats(raw: Dictionary) -> void:
	suspicion_scale = _limited(&"suspicion_scale", 1.0 + float(raw.get("suspicion_scale", 0.0)))
	suspicion_scale *= 1.0 - float(_elder["suspicion_relief"]) * elder_help
	tier_shift = int(floorf(_limited(&"tier_shift", float(raw.get("tier_shift", 0.0)))))
	cry_scale = _limited(&"cry_scale", 1.0 + float(raw.get("cry_scale", 0.0)))
	calm_scale = 1.0 + float(_elder["calm_bonus"]) * elder_help
	bomb_damage = int(_limited(&"bomb_damage", float(raw.get("bomb_damage", 0.0))))
	out_scale = _limited(&"out_scale", 1.0 + float(raw.get("out_scale", 0.0)))
	heal_share = float(_elder["battle_heal"]) * elder_help


func _limited(stat: StringName, value: float) -> float:
	var bounds: Array = _limits[String(stat)]
	return clampf(value, float(bounds[0]), float(bounds[1]))


func _write_qualities(state: CampaignState, catalogue: HllStageCatalogue) -> void:
	var totals: Dictionary = {}
	for i in catalogue.count():
		for rule: Dictionary in catalogue.at(i).household_rules:
			totals[String((rule["effect"] as Dictionary)["quality"])] = 0
	for rule in active:
		var quality := String(rule["quality"])
		totals[quality] = int(totals[quality]) + int(rule["delta"])
	for quality: String in totals:
		var key := StringName(QUALITY_PREFIX + quality)
		if int(totals[quality]) != 0 or state.qualities.has(key):
			state.set_q(key, int(totals[quality]))


# --- loading -----------------------------------------------------------------------


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	_triggers = (raw["triggers"] as Dictionary).duplicate(true)
	_stats = (raw["stats"] as Dictionary).duplicate(true)
	_limits = (raw["limits"] as Dictionary).duplicate(true)
	_stage_verbs = (raw["stage_verbs"] as Dictionary).duplicate(true)
	_elder = (raw["elder"] as Dictionary).duplicate(true)
	for id: String in _triggers:
		_check_trigger(id, _triggers[id] as Dictionary)
	for quality: String in _stats:
		var stat := String((_stats[quality] as Dictionary)["stat"])
		if not STATS.has(StringName(stat)):
			problems.append("quality %s: unknown stat %s" % [quality, stat])
	for stat in STATS:
		if not _limits.has(String(stat)) or (_limits[String(stat)] as Array).size() != 2:
			problems.append("stat %s needs a [low, high] limit" % stat)
		elif float(_limits[String(stat)][0]) > float(_limits[String(stat)][1]):
			problems.append("stat %s: low is above high" % stat)


func _check_trigger(id: String, trigger: Dictionary) -> void:
	var kind := StringName(String(trigger.get("kind", "")))
	if not KINDS.has(kind):
		problems.append("trigger %s: unknown kind" % id)
		return
	var wanted: Array = {
		&"always": [],
		&"verb_at_least": ["verb", "count"],
		&"verb_missing": ["verb"],
		&"every_days": ["every", "span"],
		&"flag": ["flag"],
	}[kind]
	for field: String in wanted:
		if not trigger.has(field):
			problems.append("trigger %s: %s is missing" % [id, field])
	if problems.is_empty() and trigger.has("verb"):
		if not HllHouseholdState.VERBS.has(StringName(String(trigger["verb"]))):
			problems.append("trigger %s: %s is not a household verb" % [id, trigger["verb"]])
	if kind == &"every_days" and trigger.has("every") and trigger.has("span"):
		if int(trigger["span"]) < 1 or int(trigger["span"]) > int(trigger["every"]):
			problems.append("trigger %s: span must be 1 to every" % id)


static func _schema() -> Dictionary:
	var number := {"type": "number", "min": -100.0, "max": 100.0}
	return {
		"type": "dict",
		"required": ["version", "triggers", "stats", "stage_verbs", "limits", "elder"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"note": {"type": "string", "max": 400},
			"triggers":
			{
				"type": "dict",
				"max": 64,
				"key_max": 32,
				"values": {"type": "dict", "max": 6, "key_max": 16, "values": {"type": "value"}},
			},
			"stats":
			{
				"type": "dict",
				"max": 32,
				"key_max": 32,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["stat", "per_delta"],
					"fields": {"stat": {"type": "string", "max": 32}, "per_delta": number},
				},
			},
			"stage_verbs":
			{
				"type": "dict",
				"max": 32,
				"key_max": 32,
				"values":
				{"type": "dict", "max": 12, "key_max": 32, "values": {"type": "string", "max": 32}},
			},
			"limits":
			{
				"type": "dict",
				"max": 16,
				"key_max": 32,
				"values": {"type": "array", "max": 2, "items": number},
			},
			"elder":
			{
				"type": "dict",
				"strict": true,
				"required": ["suspicion_relief", "calm_bonus", "battle_heal"],
				"fields":
				{
					"suspicion_relief": {"type": "number", "min": 0.0, "max": 0.9},
					"calm_bonus": {"type": "number", "min": 0.0, "max": 4.0},
					"battle_heal": {"type": "number", "min": 0.0, "max": 0.3},
				},
			},
		},
	}
