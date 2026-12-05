class_name HllEffectsData
extends RefCounted
## Everything the effects system remembers, and its saved form: the campaign section
## `effects` (D139). The save version is the integrator's to bump; this section carries
## its own `version` so it can be read on its own.
##
## A save is untrusted: `restore` checks the schema, then drops what the content no longer
## defines and clamps what the content now limits, and changes nothing on a problem.

const SECTION: String = "effects"
const SAVE_VERSION: int = 1
const MAX_ACTORS: int = 6
const MAX_ACTIVE: int = 12
const MAX_TALLY: int = 40
const MAX_PICKS: int = 64
const MAX_SEEN_POOLS: int = 128
const MAX_SEEN_PER_POOL: int = 64
const MAX_DISCOVERED: int = 256
const MAX_AMOUNT: float = 50.0
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

var actors: Dictionary[StringName, Held] = {}
var discovered_rules: Array[StringName] = []
var discovered_states: Array[StringName] = []
## Nights settled so far. It is part of every roll, so the same day twice rolls differently.
var settles: int = 0
## Narration entries already told: pool key -> indices used since the pool was last full.
var seen: Dictionary[String, Array] = {}


## One state a baby holds.
class Entry:
	extends RefCounted
	var id: StringName = &""
	var level: int = 1
	var nights: int = 1
	## The rule that gave it and the day's tally it came from, so the screen can say why.
	var cause: StringName = &""
	var amount: float = 0.0


## One baby's states, the day's tally and what each rule gave it last.
class Held:
	extends RefCounted
	## States in the order they were gained.
	var order: Array[StringName] = []
	var entries: Dictionary[StringName, Entry] = {}
	var tally: Dictionary[StringName, float] = {}
	## rule id -> [last state, the one before] it gave this baby.
	var picks: Dictionary[StringName, Array] = {}

	func drop(id: StringName) -> void:
		order.erase(id)
		entries.erase(id)


## The shape of `to_dict`, as a spec for HllSchema.
static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": ID_PATTERN}
	var entry := {
		"type": "dict",
		"strict": true,
		"required": ["id", "level", "nights", "cause", "amount"],
		"fields":
		{
			"id": id_text,
			"level": {"type": "int", "min": 1, "max": HllEffectRule.MAX_LEVEL},
			"nights": {"type": "int", "min": 1, "max": HllEffectState.MAX_NIGHTS},
			"cause": {"type": "string", "pattern": "^([a-z][a-z0-9_]{0,63})?$"},
			"amount": {"type": "number", "min": 0.0, "max": MAX_AMOUNT},
		},
	}
	var baby := {
		"type": "dict",
		"strict": true,
		"required": ["states", "tally", "picks"],
		"fields":
		{
			"states": {"type": "array", "max": MAX_ACTIVE, "items": entry},
			"tally":
			{
				"type": "dict",
				"max": MAX_TALLY,
				"key_max": 64,
				"values": {"type": "number", "min": 0.0, "max": MAX_AMOUNT},
			},
			"picks":
			{
				"type": "dict",
				"max": MAX_PICKS,
				"key_max": 64,
				"values": {"type": "array", "max": 2, "items": id_text},
			},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		["version", "settles", "actors", "discovered_rules", "discovered_states", "seen"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1000},
			"settles": {"type": "int", "min": 0, "max": 1000000},
			"actors": {"type": "dict", "max": MAX_ACTORS, "key_max": 64, "values": baby},
			"discovered_rules": {"type": "array", "max": MAX_DISCOVERED, "items": id_text},
			"discovered_states": {"type": "array", "max": MAX_DISCOVERED, "items": id_text},
			"seen":
			{
				"type": "dict",
				"max": MAX_SEEN_POOLS,
				"key_max": 72,
				"values":
				{
					"type": "array",
					"max": MAX_SEEN_PER_POOL,
					"items": {"type": "int", "min": 0, "max": 100000},
				},
			},
		},
	}


## The section of a game that has not started: valid against `schema`.
static func default_section() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"settles": 0,
		"actors": {},
		"discovered_rules": [],
		"discovered_states": [],
		"seen": {},
	}


func to_dict() -> Dictionary:
	var saved: Dictionary = {}
	for actor in _sorted(actors.keys()):
		var held: Held = actors[actor]
		var states: Array = []
		for id in held.order:
			var entry: Entry = held.entries[id]
			(
				states
				. append(
					{
						"id": String(id),
						"level": entry.level,
						"nights": entry.nights,
						"cause": String(entry.cause),
						"amount": entry.amount,
					}
				)
			)
		var picks: Dictionary = {}
		for rule_id in _sorted(held.picks.keys()):
			picks[String(rule_id)] = _names(held.picks[rule_id])
		var tally: Dictionary = {}
		for activity_id in _sorted(held.tally.keys()):
			tally[String(activity_id)] = held.tally[activity_id]
		saved[String(actor)] = {"states": states, "tally": tally, "picks": picks}
	var told: Dictionary = {}
	for key in seen.keys():
		told[key] = seen[key].duplicate()
	return {
		"version": SAVE_VERSION,
		"settles": settles,
		"actors": saved,
		"discovered_rules": _names(discovered_rules),
		"discovered_states": _names(discovered_states),
		"seen": told,
	}


## Replaces the state from saved data. `expected` is the babies of the household (empty
## to accept whatever was saved). Returns "" or the problem; nothing changes on a problem.
func restore(
	data: Variant, catalogue: HllEffectsCatalogue, expected: Array[StringName] = []
) -> String:
	if not data is Dictionary:
		return "effects is not a dictionary"
	var saved: Dictionary = data
	var problem := HllSchema.validate(saved, schema())
	if not problem.is_empty():
		return problem
	var pattern := RegEx.create_from_string(ID_PATTERN)
	var names: Array[StringName] = []
	for name: String in saved["actors"]:
		if pattern.search(name) == null:
			return "a baby id is not lower snake case"
		names.append(StringName(name))
	if not expected.is_empty() and not _same_set(names, expected):
		return "the saved babies are not these babies"
	var loaded: Dictionary[StringName, Held] = {}
	for name in names:
		loaded[name] = _load_held(saved["actors"][String(name)], catalogue)
	actors = loaded
	settles = int(saved["settles"])
	discovered_rules = _known_rules(saved["discovered_rules"], catalogue)
	discovered_states = _known_states(saved["discovered_states"], catalogue)
	seen = _load_seen(saved["seen"])
	return ""


func _load_held(saved: Dictionary, catalogue: HllEffectsCatalogue) -> Held:
	var held := Held.new()
	for item: Dictionary in saved["states"]:
		var id := StringName(item["id"])
		var def := catalogue.state(id)
		if def == null or def.is_combo() or held.entries.has(id):
			continue
		var entry := Entry.new()
		entry.id = id
		entry.level = mini(int(item["level"]), def.max_level)
		entry.nights = mini(int(item["nights"]), def.max_nights)
		entry.cause = (
			StringName(item["cause"]) if catalogue.rule(StringName(item["cause"])) != null else &""
		)
		entry.amount = float(item["amount"])
		held.order.append(id)
		held.entries[id] = entry
	for activity_id: String in saved["tally"]:
		if catalogue.has_activity(StringName(activity_id)):
			held.tally[StringName(activity_id)] = float(saved["tally"][activity_id])
	for rule_id: String in saved["picks"]:
		if catalogue.rule(StringName(rule_id)) == null:
			continue
		var picked: Array[StringName] = []
		for state_id: String in saved["picks"][rule_id]:
			if catalogue.state(StringName(state_id)) != null:
				picked.append(StringName(state_id))
		held.picks[StringName(rule_id)] = picked
	return held


func _load_seen(saved: Dictionary) -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	for key: String in saved:
		var indices: Array = []
		for index: Variant in saved[key]:
			if not indices.has(int(index)):
				indices.append(int(index))
		out[key] = indices
	return out


func _known_rules(names: Array, catalogue: HllEffectsCatalogue) -> Array[StringName]:
	var out: Array[StringName] = []
	for text: String in names:
		var id := StringName(text)
		if catalogue.rule(id) != null and not out.has(id):
			out.append(id)
	return out


func _known_states(names: Array, catalogue: HllEffectsCatalogue) -> Array[StringName]:
	var out: Array[StringName] = []
	for text: String in names:
		var id := StringName(text)
		if catalogue.state(id) != null and not out.has(id):
			out.append(id)
	return out


static func _same_set(a: Array[StringName], b: Array[StringName]) -> bool:
	var left := a.duplicate()
	var right := b.duplicate()
	left.sort()
	right.sort()
	return left == right


static func _sorted(keys: Array) -> Array:
	var out := keys.duplicate()
	out.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	return out


static func _names(ids: Array) -> Array:
	var out: Array = []
	for id: Variant in ids:
		out.append(String(id))
	return out
