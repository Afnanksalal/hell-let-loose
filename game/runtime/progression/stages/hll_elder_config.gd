class_name HllElderConfig
extends RefCounted
## The numbers and words for the grown-up characters of a past generation
## (game/data/aging/elders.json, D153 to D155): how long a season is, how fast each role fades,
## how many lines and how much help a fully present elder gives, how personality is read from
## history and the parts their lines are built from.

const PATH: String = "res://game/data/aging/elders.json"
const ROLE_PARENT: StringName = &"parent"
const ROLE_NEIGHBOUR: StringName = &"neighbour"
const MAX_SEASON_DAYS: int = 365
## data list name -> singular used in the localization key
const PARTS: Dictionary = {"openers": "opener", "bodies": "body", "closers": "closer"}

var problems: Array[String] = []
var season_days: int = 14
var max_parents: int = 2
var max_neighbours: int = 4
var remembered_per_elder: int = 6
var trait_base: int = 10
var trait_span: int = 80
## trait -> weight toward being picked as a parent
var parent_score: Dictionary = {}
## role -> {fade_per_season, max_lines_per_day, help}
var roles: Dictionary = {}
## trait -> {openers, bodies, closers}
var voice: Dictionary = {}
## trait -> Array[String]
var echoes: Dictionary = {}


static func load_default() -> HllElderConfig:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllElderConfig.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	return from_dict(HllSaveCodec.revive(json.data) as Dictionary)


static func from_dict(raw: Dictionary) -> HllElderConfig:
	var out := HllElderConfig.new()
	out._load(raw)
	return out


func is_valid() -> bool:
	return problems.is_empty()


func fade_of(role: StringName) -> float:
	return float((roles.get(role, {}) as Dictionary).get("fade_per_season", 1.0))


func lines_of(role: StringName) -> int:
	return int((roles.get(role, {}) as Dictionary).get("max_lines_per_day", 0))


func help_of(role: StringName) -> float:
	return float((roles.get(role, {}) as Dictionary).get("help", 0.0))


static func voice_key(trait_id: StringName, part: String, index: int) -> String:
	return "elder.voice.%s.%s_%d" % [trait_id, part, index]


static func echo_key(trait_id: StringName, index: int) -> String:
	return "elder.echo.%s.%d" % [trait_id, index]


## Every text the elders speak: localization key -> source text.
func texts() -> Dictionary:
	var out: Dictionary = {}
	for trait_id: StringName in voice:
		var parts: Dictionary = voice[trait_id]
		for part: String in PARTS:
			var list: Array = parts[part]
			for i in list.size():
				out[voice_key(trait_id, String(PARTS[part]), i)] = list[i]
	for trait_id: StringName in echoes:
		var list: Array = echoes[trait_id]
		for i in list.size():
			out[echo_key(trait_id, i)] = list[i]
	return out


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	season_days = int(raw["season_days"])
	max_parents = int(raw["max_parents"])
	max_neighbours = int(raw["max_neighbours"])
	remembered_per_elder = int(raw["remembered_per_elder"])
	trait_base = int(raw["traits"]["base"])
	trait_span = int(raw["traits"]["span"])
	for name: Variant in raw["traits"]["parent_score"]:
		parent_score[StringName(name)] = int(raw["traits"]["parent_score"][name])
	for role: Variant in raw["roles"]:
		roles[StringName(role)] = (raw["roles"][role] as Dictionary).duplicate()
	for name: Variant in raw["voice"]:
		voice[StringName(name)] = (raw["voice"][name] as Dictionary).duplicate(true)
	for name: Variant in raw["echoes"]:
		echoes[StringName(name)] = (raw["echoes"][name] as Array).duplicate()
	for trait_id in HllStageProfile.TRAITS:
		if not parent_score.has(trait_id) or not voice.has(trait_id) or not echoes.has(trait_id):
			problems.append("trait %s needs a parent score, a voice and echoes" % trait_id)
	if trait_base * 5 + trait_span > 500:
		problems.append("traits.base and span are too large")
	for role in [ROLE_PARENT, ROLE_NEIGHBOUR]:
		if not roles.has(role):
			problems.append("role %s is missing" % role)
	for trait_id: StringName in voice:
		for body: String in (voice[trait_id] as Dictionary)["bodies"]:
			if not body.contains("{verb}"):
				problems.append("a %s body does not use {verb}" % trait_id)
	for trait_id: StringName in echoes:
		for line: String in echoes[trait_id]:
			if not line.contains("{name}"):
				problems.append("a %s echo does not use {name}" % trait_id)


static func _schema() -> Dictionary:
	var line := {"type": "string", "min": 1, "max": 200}
	var lines := {"type": "array", "min": 2, "max": 12, "items": line}
	var parts := {
		"type": "dict",
		"strict": true,
		"required": ["openers", "bodies", "closers"],
		"fields": {"openers": lines, "bodies": lines, "closers": lines},
	}
	var trait_map := {
		"type": "dict", "max": 8, "key_max": 32, "values": {"type": "int", "min": 0, "max": 10}
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"season_days",
			"max_parents",
			"max_neighbours",
			"roles",
			"traits",
			"remembered_per_elder",
			"voice",
			"echoes"
		],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"note": {"type": "string", "max": 400},
			"season_days": {"type": "int", "min": 1, "max": MAX_SEASON_DAYS},
			"max_parents": {"type": "int", "min": 0, "max": 4},
			"max_neighbours": {"type": "int", "min": 0, "max": 8},
			"remembered_per_elder": {"type": "int", "min": 0, "max": 12},
			"roles":
			{
				"type": "dict",
				"max": 4,
				"key_max": 32,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["fade_per_season", "max_lines_per_day", "help"],
					"fields":
					{
						"fade_per_season": {"type": "number", "min": 0.01, "max": 1.0},
						"max_lines_per_day": {"type": "int", "min": 0, "max": 12},
						"help": {"type": "number", "min": 0.0, "max": 1.0},
					},
				},
			},
			"traits":
			{
				"type": "dict",
				"strict": true,
				"required": ["parent_score", "base", "span"],
				"fields":
				{
					"parent_score": trait_map,
					"base": {"type": "int", "min": 0, "max": 50},
					"span": {"type": "int", "min": 0, "max": 100},
				},
			},
			"voice": {"type": "dict", "max": 8, "key_max": 32, "values": parts},
			"echoes": {"type": "dict", "max": 8, "key_max": 32, "values": lines},
		},
	}
