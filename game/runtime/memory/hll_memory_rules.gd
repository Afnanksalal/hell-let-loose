class_name HllMemoryRules
extends RefCounted
## What is remembered, how fast it fades and how it comes back, as data
## (game/data/aging/memory_rules.json, D082, D083). A kind sets a start strength and scales
## the fade and the gain of the shared tuning in HllAgingConfig. A capture rule says which
## real event makes which memory. Recovery says what a keepsake can restore. A data set with
## `problems` is never used.

const PATH: String = "res://game/data/aging/memory_rules.json"
const TABLE_MEMORY: StringName = &"memory"
const TABLE_HABITS: StringName = &"habits"
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const EVENT_TYPES: Array[StringName] = [
	&"story_choice", &"household_verb", &"battle_move", &"battle_end", &"friendship"
]

var problems: Array[String] = []
var recovery_to: float = 0.35
var cooldown_days: int = 3
var max_recoveries: int = 3
var cite_strength: float = 0.25

var _kinds: Dictionary = {}
var _captures: Array[Dictionary] = []


static func load_default() -> HllMemoryRules:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllMemoryRules.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	return from_dict(HllSaveCodec.revive(json.data) as Dictionary)


static func from_dict(raw: Dictionary) -> HllMemoryRules:
	var rules := HllMemoryRules.new()
	rules._load(raw)
	return rules


func is_valid() -> bool:
	return problems.is_empty()


func has_kind(kind: StringName) -> bool:
	return _kinds.has(kind)


func kind_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _kinds:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func start_of(kind: StringName) -> float:
	return float((_kinds.get(kind, {}) as Dictionary).get("start", 0.0))


## The aging tuning of one kind: `base` with the fade and gain scaled by the kind.
func config_for(kind: StringName, base: HllAgingConfig) -> HllAgingConfig:
	var entry: Dictionary = _kinds.get(kind, {})
	var out := HllAgingConfig.new()
	out.gain_base = clampf(base.gain_base * float(entry.get("gain_scale", 1.0)), 0.0, 1.0)
	out.fade_base = clampf(base.fade_base * float(entry.get("fade_scale", 1.0)), 0.0, 0.5)
	out.age_fade_per_day = base.age_fade_per_day
	out.strength_resist = base.strength_resist
	out.forget_below = base.forget_below
	out.start_strength = float(entry.get("start", base.start_strength))
	return out


## The rule that an event of this type fits, or {} when none does. The first match wins.
## An event is a dictionary with a `type` and the fields the rule's id template names.
func capture_for(event: Dictionary) -> Dictionary:
	for rule in _captures:
		if rule["event"] != event.get("type"):
			continue
		var matched := true
		for field: StringName in rule["match"]:
			matched = matched and str(event.get(field, "")) == str(rule["match"][field])
		if matched:
			return rule.duplicate(true)
	return {}


## Fills the id template of a rule from an event. Returns "" when a field is missing or the
## result is not a valid id.
func memory_id_for(rule: Dictionary, event: Dictionary) -> StringName:
	var text: String = rule["id"]
	for field: String in _template_fields(text):
		if not event.has(field):
			return &""
		text = text.replace("{%s}" % field, str(event[field]).to_lower())
	if RegEx.create_from_string(ID_PATTERN).search(text) == null:
		return &""
	return StringName(text)


# --- loading -----------------------------------------------------------------------


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	var pattern := RegEx.create_from_string(ID_PATTERN)
	for key: String in raw["kinds"]:
		var entry: Dictionary = raw["kinds"][key]
		if pattern.search(key) == null:
			problems.append("kind '%s' is not a valid id" % key)
		_kinds[StringName(key)] = {
			"start": float(entry["start"]),
			"fade_scale": float(entry["fade_scale"]),
			"gain_scale": float(entry["gain_scale"]),
		}
	for item: Dictionary in raw["captures"]:
		_load_capture(item)
	var recovery: Dictionary = raw["recovery"]
	recovery_to = float(recovery["restore_to"])
	cooldown_days = int(recovery["cooldown_days"])
	max_recoveries = int(recovery["max_per_memory"])
	cite_strength = float((raw["finale"] as Dictionary)["min_strength_to_cite"])
	if recovery_to <= 0.0:
		problems.append("recovery.restore_to must be above 0 or a memory cannot come back")


func _load_capture(item: Dictionary) -> void:
	var event := StringName(item["event"] as String)
	var kind := StringName(item["kind"] as String)
	var table := StringName(item["table"] as String)
	if not EVENT_TYPES.has(event):
		problems.append("capture: unknown event type %s" % event)
		return
	if not _kinds.has(kind):
		problems.append("capture %s: unknown kind %s" % [event, kind])
		return
	if table != TABLE_MEMORY and table != TABLE_HABITS:
		problems.append("capture %s: table must be memory or habits" % event)
		return
	var anchor := StringName(item.get("anchor", "") as String)
	var match_fields: Dictionary = {}
	var given: Dictionary = item.get("match", {})
	for field: String in given:
		match_fields[StringName(field)] = given[field]
	(
		_captures
		. append(
			{
				"event": event,
				"kind": kind,
				"table": table,
				"id": String(item["id"]),
				"anchor": anchor,
				"match": match_fields,
			}
		)
	)


static func _template_fields(text: String) -> Array[String]:
	var out: Array[String] = []
	var finder := RegEx.create_from_string("\\{([a-z_]+)\\}")
	for found in finder.search_all(text):
		out.append(found.get_string(1))
	return out


static func _schema() -> Dictionary:
	var text := {"type": "string", "max": 200}
	var number := {"type": "number", "min": 0.0, "max": 10.0}
	return {
		"type": "dict",
		"required": ["version", "kinds", "captures", "recovery", "finale"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"note": text,
			"kinds":
			{
				"type": "dict",
				"max": 32,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["start", "fade_scale", "gain_scale"],
					"fields":
					{
						"start": {"type": "number", "min": 0.0, "max": 1.0},
						"fade_scale": number,
						"gain_scale": number
					},
				},
			},
			"captures":
			{
				"type": "array",
				"max": 64,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["event", "kind", "table", "id"],
					"fields":
					{
						"event": text,
						"kind": text,
						"table": text,
						"id": text,
						"anchor": text,
						"match":
						{"type": "dict", "max": 8, "key_max": 32, "values": {"type": "value"}},
					},
				},
			},
			"recovery":
			{
				"type": "dict",
				"strict": true,
				"required": ["restore_to", "cooldown_days", "max_per_memory"],
				"fields":
				{
					"restore_to": {"type": "number", "min": 0.0, "max": 1.0},
					"cooldown_days": {"type": "int", "min": 0, "max": 365},
					"max_per_memory": {"type": "int", "min": 0, "max": 100},
				},
			},
			"finale":
			{
				"type": "dict",
				"strict": true,
				"required": ["min_strength_to_cite"],
				"fields": {"min_strength_to_cite": {"type": "number", "min": 0.0, "max": 1.0}},
			},
		},
	}
