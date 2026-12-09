class_name HllItemTables
extends RefCounted
## The rule tables of the item system as data: limits, the crate, crafting verbs, what a
## mission outcome drops, the failure and hint grammar (game/data/items/crafting.json) and
## the name and flavour grammar (game/data/items/naming.json). `load_default` reads the
## shipped files; `from_dicts` takes any dictionaries so tests can try bad data.
## `problems` lists everything wrong, and a table set with problems is never used.

const CRAFTING_PATH: String = "res://game/data/items/crafting.json"
const NAMING_PATH: String = "res://game/data/items/naming.json"
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const NAME_FIELDS: Array[String] = ["base", "pre", "suf", "title", "owner", "nick"]
const CLOSER_FIELDS: Array[String] = ["smell", "smell2", "warning", "rumor"]
const HINT_FIELDS: Array[String] = ["a", "b", "verb"]
const LIMIT_KEYS: Array[String] = [
	"max_items",
	"max_stack",
	"max_heirlooms",
	"max_tried",
	"max_names",
	"max_claims",
]
const KINDS: Array[StringName] = [&"gear", &"skill", &"cosmetic"]
const MAX_TEXT: int = 160
const MAX_LIST: int = 64

static var _shared: HllItemTables = null

var problems: Array[String] = []

var _limits: Dictionary = {}
var _crate_cost: Dictionary = {}
var _crate_kinds: Dictionary = {}
var _hint_after: int = 3
var _verbs: Dictionary = {}
var _drops: Dictionary = {}
var _lists: Dictionary = {}
var _templates: Array[Dictionary] = []


static func load_default() -> HllItemTables:
	var crafting := _read(CRAFTING_PATH)
	var naming := _read(NAMING_PATH)
	if crafting.is_empty() or naming.is_empty():
		var broken := HllItemTables.new()
		broken.problems.append(
			"%s or %s cannot be read as a JSON object" % [CRAFTING_PATH, NAMING_PATH]
		)
		return broken
	return from_dicts(crafting, naming)


## The shipped tables, read once.
static func shared() -> HllItemTables:
	if _shared == null:
		_shared = load_default()
	return _shared


static func from_dicts(crafting: Dictionary, naming: Dictionary) -> HllItemTables:
	var tables := HllItemTables.new()
	tables._load(crafting, naming)
	return tables


static func _read(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return HllSaveCodec.revive(json.data) as Dictionary


func is_valid() -> bool:
	return problems.is_empty()


# --- reads -------------------------------------------------------------------------


func limit(name: String) -> int:
	return int(_limits.get(name, 0))


func crate_cost() -> Dictionary:
	return _crate_cost.duplicate()


## Item kind -> weight for a mystery crate.
func crate_kinds() -> Dictionary:
	return _crate_kinds.duplicate()


## Dud attempts in a row before the table hints at a recipe.
func hint_after() -> int:
	return _hint_after


func verb_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _verbs:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func has_verb(id: StringName) -> bool:
	return _verbs.has(id)


## {name, summary, min_stage, unlock, min_inputs, max_inputs}. Empty for an unknown verb.
func verb(id: StringName) -> Dictionary:
	return (_verbs.get(id, {}) as Dictionary).duplicate()


## {ingredients, item_pct} for a mission outcome. Empty when the outcome drops nothing.
func drop_for(outcome: StringName) -> Dictionary:
	return (_drops.get(outcome, {}) as Dictionary).duplicate()


## A named text list: titles, owners, nicks, closers, smells, warnings, rumors, hints,
## crate_names, dud_openers, dud_results, dud_closers, dud_locked.
func strings(list_name: String) -> Array[String]:
	var out: Array[String] = []
	for entry: String in _lists.get(list_name, []):
		out.append(entry)
	return out


## The name templates: {text, needs, min_rarity, max_rarity}.
func templates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _templates:
		out.append(entry.duplicate(true))
	return out


## Every localizable string of the tables: key -> source text. The name templates are not
## among them: a generated item name is English only for now (D228), and a template made of
## placeholders would match any text in the UI text audit.
func texts() -> Dictionary:
	var out: Dictionary = {}
	var names: Array = _lists.keys()
	names.sort()
	for list_name: String in names:
		var list: Array = _lists[list_name]
		for i in list.size():
			out["item.%s.%d" % [list_name, i]] = list[i]
	for id in verb_ids():
		out["item.verb.%s.name" % id] = _verbs[id]["name"]
		out["item.verb.%s.summary" % id] = _verbs[id]["summary"]
	return out


# --- loading -----------------------------------------------------------------------


func _load(crafting: Dictionary, naming: Dictionary) -> void:
	var shape := HllSchema.validate(crafting, _crafting_schema())
	if not shape.is_empty():
		problems.append("crafting: " + shape)
	shape = HllSchema.validate(naming, _naming_schema())
	if not shape.is_empty():
		problems.append("naming: " + shape)
	if not problems.is_empty():
		return
	_load_crafting(crafting)
	_load_naming(naming)
	_check_crafting()
	_check_naming()


func _load_crafting(raw: Dictionary) -> void:
	for key: String in raw["limits"]:
		_limits[key] = int(raw["limits"][key])
	for key: String in raw["crate"]["cost"]:
		_crate_cost[StringName(key)] = int(raw["crate"]["cost"][key])
	for key: String in raw["crate"]["kinds"]:
		_crate_kinds[StringName(key)] = int(raw["crate"]["kinds"][key])
	_hint_after = int(raw["hint_after"])
	for key: String in raw["verbs"]:
		var entry: Dictionary = raw["verbs"][key]
		_verbs[StringName(key)] = {
			"name": String(entry["name"]),
			"summary": String(entry["summary"]),
			"min_stage": int(entry["min_stage"]),
			"unlock": StringName(entry["unlock"] as String),
			"min_inputs": int(entry["min_inputs"]),
			"max_inputs": int(entry["max_inputs"]),
		}
	for key: String in raw["drops"]:
		_drops[StringName(key)] = {
			"ingredients": int(raw["drops"][key]["ingredients"]),
			"item_pct": int(raw["drops"][key]["item_pct"]),
		}
	_lists["dud_openers"] = _as_strings(raw["dud"]["openers"])
	_lists["dud_results"] = _as_strings(raw["dud"]["results"])
	_lists["dud_closers"] = _as_strings(raw["dud"]["closers"])
	_lists["dud_locked"] = _as_strings(raw["dud"]["locked"])
	_lists["hints"] = _as_strings(raw["hints"])
	_lists["crate_names"] = _as_strings(raw["crate_names"])


func _load_naming(raw: Dictionary) -> void:
	for list_name: String in [
		"titles", "owners", "nicks", "closers", "smells", "warnings", "rumors"
	]:
		_lists[list_name] = _as_strings(raw[list_name])
	for entry: Dictionary in raw["templates"]:
		(
			_templates
			. append(
				{
					"text": String(entry["text"]),
					"needs": _as_strings(entry["needs"]),
					"min_rarity": int(entry["min_rarity"]),
					"max_rarity": int(entry["max_rarity"]),
				}
			)
		)


func _check_crafting() -> void:
	for key in LIMIT_KEYS:
		if limit(key) < 1:
			problems.append("limit %s must be 1 or more" % key)
	if _crate_cost.is_empty():
		problems.append("the crate must cost something")
	if _crate_kinds.is_empty():
		problems.append("the crate needs at least one kind")
	for kind: StringName in _crate_kinds:
		if not KINDS.has(kind) or int(_crate_kinds[kind]) < 1:
			problems.append("crate kind %s is unknown or has no weight" % kind)
	if _hint_after < 1:
		problems.append("hint_after must be 1 or more")
	for id: StringName in _verbs:
		_check_verb(id)
	for outcome: StringName in _drops:
		var pct: int = _drops[outcome]["item_pct"]
		if pct < 0 or pct > 100 or int(_drops[outcome]["ingredients"]) < 0:
			problems.append("drops for %s are out of range" % outcome)
	for hint: String in _lists["hints"]:
		_check_fields("hint", hint, HINT_FIELDS)


func _check_verb(id: StringName) -> void:
	var entry: Dictionary = _verbs[id]
	if RegEx.create_from_string(ID_PATTERN).search(String(id)) == null:
		problems.append("verb %s is not a valid id" % id)
	var low: int = entry["min_inputs"]
	var high: int = entry["max_inputs"]
	if low < 1 or high < low or high > 4:
		problems.append("verb %s: inputs must be 1 to 4 with min at most max" % id)
	if not HllItemStage.is_valid(int(entry["min_stage"])):
		problems.append("verb %s: min_stage must be 0 to 4" % id)


func _check_naming() -> void:
	var open_ranks: Dictionary = {}
	for i in _templates.size():
		var entry := _templates[i]
		var text: String = entry["text"]
		var needs: Array = entry["needs"]
		if not text.contains("{base}"):
			problems.append("template %d has no {base}" % i)
		_check_fields("template %d" % i, text, NAME_FIELDS)
		for field: String in ["pre", "suf"]:
			if text.contains("{%s}" % field) != needs.has(field):
				problems.append("template %d: needs and placeholders disagree on %s" % [i, field])
		if int(entry["min_rarity"]) > int(entry["max_rarity"]):
			problems.append("template %d: min_rarity is above max_rarity" % i)
		if needs.is_empty():
			for rank in range(int(entry["min_rarity"]), int(entry["max_rarity"]) + 1):
				open_ranks[rank] = true
	for rank in HllItemStage.COUNT:
		if not open_ranks.has(rank):
			problems.append("no template without needs covers rarity rank %d" % rank)
	for closer: String in _lists["closers"]:
		_check_fields("closer", closer, CLOSER_FIELDS)


func _check_fields(label: String, text: String, allowed: Array[String]) -> void:
	var regex := RegEx.create_from_string("\\{([a-z0-9_]*)\\}")
	for found in regex.search_all(text):
		if not allowed.has(found.get_string(1)):
			problems.append("%s uses an unknown field {%s}" % [label, found.get_string(1)])


static func _as_strings(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for entry: Variant in raw:
		out.append(String(entry))
	return out


static func _crafting_schema() -> Dictionary:
	var count := {"type": "int", "min": 0, "max": 9999}
	var words := {"type": "array", "min": 1, "max": MAX_LIST, "items": _text()}
	var limits_fields: Dictionary = {}
	for key in LIMIT_KEYS:
		limits_fields[key] = count
	var verb := {
		"type": "dict",
		"strict": true,
		"required": ["name", "summary", "min_stage", "unlock", "min_inputs", "max_inputs"],
		"fields":
		{
			"name": {"type": "string", "min": 1, "max": 32},
			"summary": _text(),
			"min_stage": count,
			"unlock": {"type": "string", "max": 64},
			"min_inputs": count,
			"max_inputs": count,
		},
	}
	var drop := {
		"type": "dict",
		"strict": true,
		"required": ["ingredients", "item_pct"],
		"fields": {"ingredients": count, "item_pct": count},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"limits",
			"crate",
			"hint_after",
			"verbs",
			"drops",
			"dud",
			"hints",
			"crate_names"
		],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"note": _text(),
			"limits":
			{"type": "dict", "strict": true, "required": LIMIT_KEYS, "fields": limits_fields},
			"crate":
			{
				"type": "dict",
				"strict": true,
				"required": ["cost", "kinds"],
				"fields":
				{
					"cost": {"type": "dict", "max": 8, "key_max": 64, "values": count},
					"kinds": {"type": "dict", "max": 8, "key_max": 64, "values": count},
				},
			},
			"hint_after": count,
			"verbs": {"type": "dict", "max": 16, "key_max": 64, "values": verb},
			"drops": {"type": "dict", "max": 16, "key_max": 64, "values": drop},
			"dud":
			{
				"type": "dict",
				"strict": true,
				"required": ["openers", "results", "closers", "locked"],
				"fields": {"openers": words, "results": words, "closers": words, "locked": words},
			},
			"hints": words,
			"crate_names": words,
		},
	}


static func _naming_schema() -> Dictionary:
	var words := {"type": "array", "min": 1, "max": MAX_LIST, "items": _text()}
	var template := {
		"type": "dict",
		"strict": true,
		"required": ["text", "needs", "min_rarity", "max_rarity"],
		"fields":
		{
			"text": _text(),
			"needs": {"type": "array", "max": 8, "items": {"type": "string", "max": 16}},
			"min_rarity": {"type": "int", "min": 0, "max": 4},
			"max_rarity": {"type": "int", "min": 0, "max": 4},
		},
	}
	var fields: Dictionary = {
		"version": {"type": "int", "min": 1, "max": 1},
		"note": _text(),
		"templates": {"type": "array", "min": 1, "max": MAX_LIST, "items": template},
	}
	var required: Array[String] = ["version", "templates"]
	for list_name: String in [
		"titles", "owners", "nicks", "closers", "smells", "warnings", "rumors"
	]:
		fields[list_name] = words
		required.append(list_name)
	return {"type": "dict", "strict": true, "required": required, "fields": fields}


static func _text() -> Dictionary:
	return {"type": "string", "min": 1, "max": MAX_TEXT}


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
