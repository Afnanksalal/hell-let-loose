class_name HllAgeRules
extends RefCounted
## The aging stages and the rules around them, as data (game/data/aging/stages.json, D084).
##
## The stage ids are baby, toddler, kid, teen and adult (D220), the same ids the stage
## catalogue, the inheritance data and the saves use. When a character moves up is not decided
## here: HllStageTransition does it at the boundary, dawn, from play progress (D151). This
## class names the stages, says which phase is the boundary, counts the story milestones and
## holds the mixed-party numbers.

const PATH: String = "res://game/data/aging/stages.json"
const MILESTONE_PREFIX: String = "milestone_"
const MAX_STAGES: int = 12

var problems: Array[String] = []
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
	var party: Dictionary = raw["party"]
	max_peer_gap = int(party["max_peer_gap"])
	mentor_power_scale = float(party["mentor_power_scale"])
	minor_assist_bonus = float(party["minor_assist_bonus"])
	var seen: Dictionary = {}
	for item: Dictionary in raw["stages"]:
		var id := String(item["id"])
		if seen.has(id):
			problems.append("stage %s is listed twice" % id)
		seen[id] = true
		_stages.append(item.duplicate())
	if _stages.size() < 2:
		problems.append("there must be at least two stages")


static func _schema() -> Dictionary:
	return {
		"type": "dict",
		"required": ["version", "trigger", "stages", "party"],
		"fields":
		{
			"version": {"type": "int", "min": 2, "max": 2},
			"draft": {"type": "bool"},
			"note": {"type": "string", "max": 300},
			"trigger":
			{
				"type": "dict",
				"strict": true,
				"required": ["boundary"],
				"fields":
				{
					"boundary": {"type": "string", "max": 16},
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
					"required": ["id"],
					"fields":
					{
						"id": {"type": "string", "pattern": "^[a-z][a-z0-9_]{0,31}$"},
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
