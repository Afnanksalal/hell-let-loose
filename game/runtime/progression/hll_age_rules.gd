class_name HllAgeRules
extends RefCounted
## The aging stages and the rules around them, as data (game/data/aging/stages.json, D084).
##
## A character moves to the next stage only when all of these hold (`check`): the campaign
## has lived enough days (the `age_days` quality, which advances once per finished day, not
## per session), the party has reached enough story milestones (campaign flags named
## `milestone_*`), enough days have passed since the last change, and the host is at the
## agreed boundary, dawn. A short session that ends before dawn changes nothing.

enum Check { READY, WRONG_PHASE, FINAL_STAGE, TOO_YOUNG, NEEDS_MILESTONES, COOLING_DOWN }

const PATH: String = "res://game/data/aging/stages.json"
const MILESTONE_PREFIX: String = "milestone_"
const MAX_STAGES: int = 12

var problems: Array[String] = []
var min_days_between: int = 0
var boundary: Phase.Id = Phase.Id.DAWN
var max_peer_gap: int = 1
var mentor_power_scale: float = 1.0
var minor_assist_bonus: float = 0.0

var _stages: Array[Dictionary] = []


static func load_default() -> HllAgeRules:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllAgeRules.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	return from_dict(HllSaveCodec.revive(json.data) as Dictionary)


static func from_dict(raw: Dictionary) -> HllAgeRules:
	var rules := HllAgeRules.new()
	rules._load(raw)
	return rules


func is_valid() -> bool:
	return problems.is_empty()


func stage_count() -> int:
	return _stages.size()


func final_index() -> int:
	return _stages.size() - 1


func stage_id(index: int) -> StringName:
	if index < 0 or index >= _stages.size():
		return &""
	return StringName(_stages[index]["id"] as String)


func index_of(id: StringName) -> int:
	for i in _stages.size():
		if StringName(_stages[i]["id"] as String) == id:
			return i
	return -1


func is_committed(index: int) -> bool:
	return index >= 0 and index < _stages.size() and bool(_stages[index]["committed"])


## Whether a character at `stage` may move to the next one now.
func check(
	stage: int, age_days: float, milestones: int, days_since_change: int, phase: Phase.Id
) -> Check:
	if stage < 0 or stage >= final_index():
		return Check.FINAL_STAGE
	if phase != boundary:
		return Check.WRONG_PHASE
	var next: Dictionary = _stages[stage + 1]
	if age_days < float(next["min_age_days"]):
		return Check.TOO_YOUNG
	if milestones < int(next["milestones"]):
		return Check.NEEDS_MILESTONES
	if days_since_change < min_days_between:
		return Check.COOLING_DOWN
	return Check.READY


## How many `milestone_*` flags the campaign has set.
static func count_milestones(state: CampaignState) -> int:
	var count := 0
	for key: StringName in state.qualities:
		if String(key).begins_with(MILESTONE_PREFIX) and state.has_flag(key):
			count += 1
	return count


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	var trigger: Dictionary = raw["trigger"]
	if String(trigger["boundary"]) != "dawn":
		problems.append("trigger.boundary must be dawn")
	min_days_between = int(trigger["min_days_between"])
	var party: Dictionary = raw["party"]
	max_peer_gap = int(party["max_peer_gap"])
	mentor_power_scale = float(party["mentor_power_scale"])
	minor_assist_bonus = float(party["minor_assist_bonus"])
	var last_days := -1
	var last_milestones := -1
	var seen: Dictionary = {}
	for item: Dictionary in raw["stages"]:
		var id := String(item["id"])
		if seen.has(id):
			problems.append("stage %s is listed twice" % id)
		seen[id] = true
		if int(item["min_age_days"]) <= last_days and not _stages.is_empty():
			problems.append("stage %s: min_age_days must rise" % id)
		if int(item["milestones"]) < last_milestones:
			problems.append("stage %s: milestones must not fall" % id)
		last_days = int(item["min_age_days"])
		last_milestones = int(item["milestones"])
		_stages.append(item.duplicate())
	if _stages.size() < 2:
		problems.append("there must be at least two stages")
	elif int((_stages[0] as Dictionary)["min_age_days"]) != 0:
		problems.append("the first stage must start at day 0")


static func _schema() -> Dictionary:
	return {
		"type": "dict",
		"required": ["version", "trigger", "stages", "party"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"draft": {"type": "bool"},
			"note": {"type": "string", "max": 300},
			"trigger":
			{
				"type": "dict",
				"strict": true,
				"required": ["boundary", "min_days_between"],
				"fields":
				{
					"boundary": {"type": "string", "max": 16},
					"min_days_between": {"type": "int", "min": 0, "max": 365},
				},
			},
			"stages":
			{
				"type": "array",
				"max": MAX_STAGES,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "min_age_days", "milestones", "committed"],
					"fields":
					{
						"id": {"type": "string", "pattern": "^[a-z][a-z0-9_]{0,31}$"},
						"min_age_days": {"type": "int", "min": 0, "max": 100000},
						"milestones": {"type": "int", "min": 0, "max": 100},
						"committed": {"type": "bool"},
					},
				},
			},
			"party":
			{
				"type": "dict",
				"strict": true,
				"required": ["max_peer_gap", "mentor_power_scale", "minor_assist_bonus"],
				"fields":
				{
					"max_peer_gap": {"type": "int", "min": 0, "max": 10},
					"mentor_power_scale": {"type": "number", "min": 0.1, "max": 1.0},
					"minor_assist_bonus": {"type": "number", "min": 0.0, "max": 0.5},
				},
			},
		},
	}
