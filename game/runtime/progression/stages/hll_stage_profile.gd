class_name HllStageProfile
extends RefCounted
## One life stage as data (game/data/aging/stages/<id>.json, D150): its verbs, threats, fight
## styles, household rules, comedy parts and the pacing that decides how long it lasts.
## Every shown text has a localization key, `stage.<id>.<kind>.<item>.<field>`, and `texts`
## lists them all with their source text.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,31}$"
const TRAITS: Array[StringName] = [&"warmth", &"mischief", &"order", &"courage", &"wit"]
const SIGNALS: Array[StringName] = [&"milestones", &"memories", &"story", &"mastery"]
const MAX_ITEMS: int = 24
const MAX_TEXT: int = 240

var id: StringName = &""
var index: int = 0
var display_name: String = ""
var tagline: String = ""
var tone_id: StringName = &""
var tone_summary: String = ""
var openers: Array[String] = []
var actions: Array[String] = []
var twists: Array[String] = []
## Each: {id, label, trait, cause}
var verbs: Array[Dictionary] = []
## Each: {id, name, text}
var threats: Array[Dictionary] = []
## Each: {id, sequence, text}
var fight_styles: Array[Dictionary] = []
## Each: {id, text, cause, duration_days, counterplay, effect: {quality, delta}}
var household_rules: Array[Dictionary] = []
var min_days: int = 0
var soft_max_days: int = 0
var floor_need: float = 1.0
## [[day, need], ...] with rising days and need that does not rise.
var curve: Array = []
var weights: Dictionary = {}
var targets: Dictionary = {}
var arcs_required: int = 0
## Each: {id, name, text}
var arcs: Array[Dictionary] = []


## A profile built from parsed JSON, or null with the first problem in `problems`.
static func from_dict(raw: Dictionary, problems: Array[String]) -> HllStageProfile:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return null
	var out := HllStageProfile.new()
	out.id = StringName(raw["id"] as String)
	out.index = int(raw["index"])
	out.display_name = raw["name"]
	out.tagline = raw["tagline"]
	var tone: Dictionary = raw["tone"]
	out.tone_id = StringName(tone["id"] as String)
	out.tone_summary = tone["summary"]
	out.openers.assign(tone["parts"]["openers"])
	out.actions.assign(tone["parts"]["actions"])
	out.twists.assign(tone["parts"]["twists"])
	out.verbs.assign(_dicts(raw["verbs"]))
	out.threats.assign(_dicts(raw["threats"]))
	out.fight_styles.assign(_dicts(raw["fight_styles"]))
	out.household_rules.assign(_dicts(raw["household_rules"]))
	var pacing: Dictionary = raw["pacing"]
	out.min_days = int(pacing["min_days"])
	out.soft_max_days = int(pacing["soft_max_days"])
	out.floor_need = float(pacing["floor"])
	out.curve = (pacing["curve"] as Array).duplicate(true)
	out.weights = _numbers(pacing["weights"])
	out.targets = _numbers(pacing["targets"])
	out.arcs_required = int(pacing["arcs_required"])
	out.arcs.assign(_dicts(pacing["arcs"]))
	var meaning := out._meaning_problems()
	for problem in meaning:
		problems.append("%s: %s" % [out.id, problem])
	return out if meaning.is_empty() else null


func verb(verb_id: StringName) -> Dictionary:
	for item in verbs:
		if StringName(item["id"] as String) == verb_id:
			return item
	return {}


func has_verb(verb_id: StringName) -> bool:
	return not verb(verb_id).is_empty()


func verb_ids() -> Array[StringName]:
	return _ids(verbs)


func threat_ids() -> Array[StringName]:
	return _ids(threats)


func fight_style_ids() -> Array[StringName]:
	return _ids(fight_styles)


func sequence_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for item in fight_styles:
		var sequence := StringName(item["sequence"] as String)
		if not out.has(sequence):
			out.append(sequence)
	return out


func arc_ids() -> Array[StringName]:
	return _ids(arcs)


static func key(stage: StringName, kind: String, item: String, field: String) -> String:
	return "stage.%s.%s.%s.%s" % [stage, kind, item, field]


## Every text of the stage: localization key -> source text.
func texts() -> Dictionary:
	var out: Dictionary = {
		key(id, "stage", "name", "text"): display_name,
		key(id, "stage", "tagline", "text"): tagline,
		key(id, "tone", String(tone_id), "summary"): tone_summary,
	}
	for i in openers.size():
		out[key(id, "tone", "opener_%d" % i, "text")] = openers[i]
	for i in actions.size():
		out[key(id, "tone", "action_%d" % i, "text")] = actions[i]
	for i in twists.size():
		out[key(id, "tone", "twist_%d" % i, "text")] = twists[i]
	for item in verbs:
		out[key(id, "verb", item["id"], "label")] = item["label"]
		out[key(id, "verb", item["id"], "cause")] = item["cause"]
	for item in threats:
		out[key(id, "threat", item["id"], "name")] = item["name"]
		out[key(id, "threat", item["id"], "text")] = item["text"]
	for item in fight_styles:
		out[key(id, "fight", item["id"], "text")] = item["text"]
	for item in household_rules:
		for field: String in ["text", "cause", "counterplay"]:
			out[key(id, "rule", item["id"], field)] = item[field]
	for item in arcs:
		out[key(id, "arc", item["id"], "name")] = item["name"]
		out[key(id, "arc", item["id"], "text")] = item["text"]
	return out


func _meaning_problems() -> Array[String]:
	var out: Array[String] = []
	for list: Array in [verbs, threats, fight_styles, household_rules, arcs]:
		var seen: Dictionary = {}
		for item: Dictionary in list:
			if seen.has(item["id"]):
				out.append("id %s is listed twice" % item["id"])
			seen[item["id"]] = true
	for item in verbs:
		if not TRAITS.has(StringName(item["trait"] as String)):
			out.append("verb %s has an unknown trait" % item["id"])
	for item in household_rules:
		if (item["effect"] as Dictionary).size() != 2:
			out.append("rule %s: effect needs a quality and a delta" % item["id"])
	for list: Array in [openers, actions, twists]:
		if list.size() < 3:
			out.append("each comedy part list needs at least three entries")
			break
	out.append_array(_pacing_problems())
	return out


func _pacing_problems() -> Array[String]:
	var out: Array[String] = []
	var last_day := -1
	var last_need := 2.0
	for point: Variant in curve:
		var pair := point as Array
		if pair.size() != 2 or not (pair[0] is float or pair[0] is int):
			out.append("a curve point must be [day, need]")
			return out
		if int(pair[0]) <= last_day:
			out.append("curve days must rise")
		if float(pair[1]) > last_need or float(pair[1]) < 0.0 or float(pair[1]) > 1.0:
			out.append("curve need must stay in 0..1 and never rise")
		last_day = int(pair[0])
		last_need = float(pair[1])
	if curve.is_empty():
		out.append("the curve needs at least one point")
		return out
	if int((curve[0] as Array)[0]) != min_days:
		out.append("the curve must start at min_days")
	if soft_max_days < min_days:
		out.append("soft_max_days is below min_days")
	if floor_need > last_need + 0.0001 or floor_need < 0.0 or floor_need > 1.0:
		out.append("floor must be within 0..1 and no higher than the last curve need")
	if arcs_required > arcs.size():
		out.append("arcs_required is more than the arcs listed")
	for name: Variant in SIGNALS:
		if not weights.has(name) or not targets.has(name):
			out.append("weights and targets need every signal")
	return out


static func _ids(list: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for item in list:
		out.append(StringName(item["id"] as String))
	return out


static func _dicts(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Variant in raw:
		out.append((item as Dictionary).duplicate(true))
	return out


static func _numbers(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for name: Variant in raw:
		out[StringName(name)] = float(raw[name])
	return out


static func _schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": ID_PATTERN}
	var text := {"type": "string", "min": 1, "max": MAX_TEXT}
	var text_list := {"type": "array", "min": 1, "max": MAX_ITEMS, "items": text}
	var signal_map := {
		"type": "dict",
		"strict": true,
		"required": ["milestones", "memories", "story", "mastery"],
		"fields":
		{
			"milestones": {"type": "number", "min": 0, "max": 1000},
			"memories": {"type": "number", "min": 0, "max": 1000},
			"story": {"type": "number", "min": 0, "max": 1000},
			"mastery": {"type": "number", "min": 0, "max": 1000},
			"arcs": {"type": "number", "min": 0, "max": 1000},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"id",
			"index",
			"name",
			"tagline",
			"tone",
			"verbs",
			"threats",
			"fight_styles",
			"household_rules",
			"pacing"
		],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"id": id_text,
			"index": {"type": "int", "min": 0, "max": 11},
			"name": text,
			"tagline": text,
			"tone":
			{
				"type": "dict",
				"strict": true,
				"required": ["id", "summary", "parts"],
				"fields":
				{
					"id": id_text,
					"summary": text,
					"parts":
					{
						"type": "dict",
						"strict": true,
						"required": ["openers", "actions", "twists"],
						"fields": {"openers": text_list, "actions": text_list, "twists": text_list},
					},
				},
			},
			"verbs":
			{
				"type": "array",
				"min": 3,
				"max": MAX_ITEMS,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "label", "trait", "cause"],
					"fields": {"id": id_text, "label": text, "trait": id_text, "cause": text},
				},
			},
			"threats":
			{
				"type": "array",
				"min": 2,
				"max": MAX_ITEMS,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "name", "text"],
					"fields": {"id": id_text, "name": text, "text": text},
				},
			},
			"fight_styles":
			{
				"type": "array",
				"min": 2,
				"max": MAX_ITEMS,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "sequence", "text"],
					"fields": {"id": id_text, "sequence": id_text, "text": text},
				},
			},
			"household_rules":
			{
				"type": "array",
				"min": 2,
				"max": MAX_ITEMS,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "text", "cause", "duration_days", "counterplay", "effect"],
					"fields":
					{
						"id": id_text,
						"text": text,
						"cause": text,
						"duration_days": {"type": "int", "min": 0, "max": 30},
						"counterplay": text,
						"effect":
						{
							"type": "dict",
							"strict": true,
							"required": ["quality", "delta"],
							"fields":
							{
								"quality": id_text,
								"delta": {"type": "int", "min": -10, "max": 10},
							},
						},
					},
				},
			},
			"pacing":
			{
				"type": "dict",
				"strict": true,
				"required":
				[
					"min_days",
					"soft_max_days",
					"floor",
					"curve",
					"weights",
					"targets",
					"arcs_required",
					"arcs"
				],
				"fields":
				{
					"min_days": {"type": "int", "min": 0, "max": 1000},
					"soft_max_days": {"type": "int", "min": 0, "max": 1000},
					"floor": {"type": "number", "min": 0.0, "max": 1.0},
					"curve":
					{
						"type": "array",
						"min": 1,
						"max": 16,
						"items": {"type": "array", "min": 2, "max": 2, "items": {"type": "number"}},
					},
					"weights": signal_map,
					"targets": signal_map,
					"arcs_required": {"type": "int", "min": 0, "max": 8},
					"arcs":
					{
						"type": "array",
						"max": 12,
						"items":
						{
							"type": "dict",
							"strict": true,
							"required": ["id", "name", "text"],
							"fields": {"id": id_text, "name": text, "text": text},
						},
					},
				},
			},
		},
	}
