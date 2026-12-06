class_name HllProgressData
extends RefCounted
## The reward model as data (game/data/progression/rewards.json): which resources exist,
## who owns each, what pays for what, which upgrades add which function and what a mission
## outcome pays. `load_default` reads the shipped file; `from_dict` takes any dictionary so
## tests can try bad data. `problems` lists everything wrong; a data set with problems is
## never used by the game (`is_valid`).
##
## Ownership (D081): `campaign` resources and upgrades belong to the host's campaign save;
## `personal` resources and cosmetics belong to each player's own file.

const PATH: String = "res://game/data/progression/rewards.json"
const OWNER_CAMPAIGN: StringName = &"campaign"
const OWNER_PERSONAL: StringName = &"personal"
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const MAX_CAP: int = 9999
const MAX_ENTRIES: int = 64

static var _reward_regex: RegEx = null

var problems: Array[String] = []

var _resources: Dictionary = {}
var _functions: Dictionary = {}
var _equipment: Dictionary = {}
var _upgrades: Dictionary = {}
var _cosmetics: Dictionary = {}
var _missions: Dictionary = {}


static func load_default() -> HllProgressData:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllProgressData.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	var raw := HllSaveCodec.revive(json.data) as Dictionary
	HllItemShop.add_shop_cosmetics(raw)
	return from_dict(raw)


static func from_dict(raw: Dictionary) -> HllProgressData:
	var data := HllProgressData.new()
	data._load(raw)
	return data


## The reward id of one attempt of one mission in one generation. A retried mission is a
## new attempt, so it earns its own reward once; a repeated request for the same attempt
## earns nothing more.
static func make_reward_id(generation: int, day: int, mission: StringName, attempt: int) -> String:
	return "g%d_d%d_%s_a%d" % [generation, day, mission, attempt]


static func is_reward_id(text: Variant) -> bool:
	if not text is String:
		return false
	if _reward_regex == null:
		_reward_regex = RegEx.create_from_string(
			"^g\\d{1,4}_d\\d{1,6}_[a-z][a-z0-9_]{0,63}_a\\d{1,3}$"
		)
	return _reward_regex.search(text as String) != null


func is_valid() -> bool:
	return problems.is_empty()


# --- reads -------------------------------------------------------------------------


func resource_ids() -> Array[StringName]:
	return _ids(_resources)


func has_resource(id: StringName) -> bool:
	return _resources.has(id)


func owner_of(resource: StringName) -> StringName:
	return StringName((_resources.get(resource, {}) as Dictionary).get("owner", &""))


func cap_of(resource: StringName) -> int:
	return int((_resources.get(resource, {}) as Dictionary).get("cap", 0))


func use_of(resource: StringName) -> String:
	return String((_resources.get(resource, {}) as Dictionary).get("use", ""))


func resources_owned_by(who: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _ids(_resources):
		if owner_of(id) == who:
			out.append(id)
	return out


func function_ids() -> Array[StringName]:
	return _ids(_functions)


func function_scope(id: StringName) -> StringName:
	return StringName((_functions.get(id, {}) as Dictionary).get("scope", &""))


func has_upgrade(id: StringName) -> bool:
	return _upgrades.has(id)


func upgrade_ids() -> Array[StringName]:
	return _ids(_upgrades)


## {equipment, cost {resource: int}, requires [ids], function}. Empty for an unknown id.
func upgrade(id: StringName) -> Dictionary:
	return (_upgrades.get(id, {}) as Dictionary).duplicate(true)


func upgrade_function(id: StringName) -> StringName:
	return StringName((_upgrades.get(id, {}) as Dictionary).get("function", &""))


func has_cosmetic(id: StringName) -> bool:
	return _cosmetics.has(id)


func cosmetic_ids() -> Array[StringName]:
	return _ids(_cosmetics)


func cosmetic_cost(id: StringName) -> int:
	return int((_cosmetics.get(id, {}) as Dictionary).get("cost", 0))


func has_mission(id: StringName) -> bool:
	return _missions.has(id)


func has_outcome(mission: StringName, outcome: StringName) -> bool:
	return (_missions.get(mission, {}) as Dictionary).has(outcome)


## What a mission outcome pays: resource -> amount.
func grants_for(mission: StringName, outcome: StringName) -> Dictionary:
	var table: Dictionary = (_missions.get(mission, {}) as Dictionary).get(outcome, {})
	return table.duplicate()


# --- loading -----------------------------------------------------------------------


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _file_schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	_load_resources(raw["resources"] as Dictionary)
	_load_functions(raw["functions"] as Dictionary)
	for key: String in raw["equipment"]:
		_equipment[StringName(key)] = true
	_load_upgrades(raw["upgrades"] as Dictionary)
	for key: String in raw["cosmetics"]:
		_cosmetics[StringName(key)] = {"cost": int(raw["cosmetics"][key]["cost"])}
	_load_missions(raw["missions"] as Dictionary)
	_check_references()


func _load_resources(table: Dictionary) -> void:
	for key: String in table:
		var entry: Dictionary = table[key]
		var who := StringName(entry["owner"] as String)
		if who != OWNER_CAMPAIGN and who != OWNER_PERSONAL:
			problems.append("resource %s: owner must be campaign or personal" % key)
			continue
		var cap := int(entry["cap"])
		if cap < 1 or cap > MAX_CAP:
			problems.append("resource %s: cap must be 1 to %d" % [key, MAX_CAP])
			continue
		if String(entry["use"]).strip_edges().is_empty():
			problems.append("resource %s: every resource needs a stated use" % key)
			continue
		_resources[StringName(key)] = {"owner": who, "cap": cap, "use": String(entry["use"])}


func _load_functions(table: Dictionary) -> void:
	for key: String in table:
		var entry: Dictionary = table[key]
		var scope := String(entry["scope"])
		if scope != "battle" and scope != "household":
			problems.append("function %s: scope must be battle or household" % key)
			continue
		_functions[StringName(key)] = {"scope": StringName(scope), "summary": entry["summary"]}


func _load_upgrades(table: Dictionary) -> void:
	for key: String in table:
		var entry: Dictionary = table[key]
		var cost: Dictionary = {}
		for resource: String in entry["cost"]:
			cost[StringName(resource)] = int(entry["cost"][resource])
		var requires: Array[StringName] = []
		for item: String in entry["requires"]:
			requires.append(StringName(item))
		_upgrades[StringName(key)] = {
			"equipment": StringName(entry["equipment"] as String),
			"cost": cost,
			"requires": requires,
			"function": StringName(entry["function"] as String),
		}


func _load_missions(table: Dictionary) -> void:
	for mission: String in table:
		var outcomes: Dictionary = {}
		for outcome: String in table[mission]:
			var grants: Dictionary = {}
			for resource: String in table[mission][outcome]:
				grants[StringName(resource)] = int(table[mission][outcome][resource])
			outcomes[StringName(outcome)] = grants
		_missions[StringName(mission)] = outcomes


func _check_references() -> void:
	var pattern := RegEx.create_from_string(ID_PATTERN)
	for group: Dictionary in [_resources, _functions, _equipment, _upgrades, _cosmetics, _missions]:
		for id: StringName in group:
			if pattern.search(String(id)) == null:
				problems.append("id '%s' is not a valid id" % id)
	for id: StringName in _upgrades:
		_check_upgrade(id)
	for id: StringName in _cosmetics:
		var cost := cosmetic_cost(id)
		if cost < 1 or not _fits_a_personal_resource(cost):
			problems.append("cosmetic %s: cost must be 1 or more and fit a personal resource" % id)
	for mission: StringName in _missions:
		for outcome: StringName in _missions[mission]:
			_check_grants(mission, outcome)
	_check_every_resource_has_a_source_and_a_use()
	_check_no_requirement_cycle()


func _check_upgrade(id: StringName) -> void:
	var entry: Dictionary = _upgrades[id]
	if not _equipment.has(entry["equipment"]):
		problems.append("upgrade %s: unknown equipment %s" % [id, entry["equipment"]])
	if not _functions.has(entry["function"]):
		problems.append("upgrade %s: unknown function %s" % [id, entry["function"]])
	var cost: Dictionary = entry["cost"]
	if cost.is_empty():
		problems.append("upgrade %s: an upgrade must cost something" % id)
	for resource: StringName in cost:
		if owner_of(resource) != OWNER_CAMPAIGN:
			problems.append("upgrade %s: %s is not a campaign resource" % [id, resource])
		elif int(cost[resource]) < 1 or int(cost[resource]) > cap_of(resource):
			problems.append("upgrade %s: cost of %s must be 1 to its cap" % [id, resource])
	for required: StringName in entry["requires"]:
		if not _upgrades.has(required) or required == id:
			problems.append("upgrade %s: unknown or self requirement %s" % [id, required])


func _check_grants(mission: StringName, outcome: StringName) -> void:
	var grants: Dictionary = _missions[mission][outcome]
	for resource: StringName in grants:
		if not _resources.has(resource):
			problems.append("mission %s/%s: unknown resource %s" % [mission, outcome, resource])
		elif int(grants[resource]) < 1 or int(grants[resource]) > cap_of(resource):
			problems.append("mission %s/%s: %s must be 1 to its cap" % [mission, outcome, resource])


func _fits_a_personal_resource(cost: int) -> bool:
	for resource: StringName in resources_owned_by(OWNER_PERSONAL):
		if cost <= cap_of(resource):
			return true
	return false


## Each resource is paid by some mission and has a use, or the data is wrong.
func _check_every_resource_has_a_source_and_a_use() -> void:
	for resource: StringName in _resources:
		var paid := false
		for mission: StringName in _missions:
			for outcome: StringName in _missions[mission]:
				paid = paid or (_missions[mission][outcome] as Dictionary).has(resource)
		var spent := false
		for id: StringName in _upgrades:
			spent = spent or (_upgrades[id]["cost"] as Dictionary).has(resource)
		if owner_of(resource) == OWNER_PERSONAL:
			spent = spent or not _cosmetics.is_empty()
		if not paid:
			problems.append("resource %s: no mission pays it" % resource)
		if not spent:
			problems.append("resource %s: nothing can be bought with it" % resource)


func _check_no_requirement_cycle() -> void:
	for start: StringName in _upgrades:
		var seen: Dictionary = {}
		var queue: Array[StringName] = [start]
		while not queue.is_empty():
			var current: StringName = queue.pop_back()
			var next: Array = (_upgrades.get(current, {}) as Dictionary).get("requires", [])
			for required: StringName in next:
				if required == start:
					problems.append("upgrade %s: requirements loop back to it" % start)
					return
				if not seen.has(required):
					seen[required] = true
					queue.append(required)


static func _ids(table: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in table:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func _file_schema() -> Dictionary:
	var text := {"type": "string", "max": 200}
	var amount := {"type": "int", "min": 0, "max": MAX_CAP}
	var amounts := {"type": "dict", "max": MAX_ENTRIES, "key_max": 64, "values": amount}
	var by_name := {"type": "dict", "max": MAX_ENTRIES, "key_max": 64}
	var resource := {
		"type": "dict",
		"strict": true,
		"required": ["owner", "cap", "use"],
		"fields": {"owner": text, "cap": amount, "use": text},
	}
	var function := {
		"type": "dict",
		"strict": true,
		"required": ["scope", "summary"],
		"fields": {"scope": text, "summary": text},
	}
	var upgrade := {
		"type": "dict",
		"strict": true,
		"required": ["equipment", "cost", "requires", "function"],
		"fields":
		{
			"equipment": text,
			"cost": amounts,
			"requires": {"type": "array", "max": 8, "items": text},
			"function": text,
		},
	}
	var cosmetic := {
		"type": "dict", "strict": true, "required": ["cost"], "fields": {"cost": amount}
	}
	return {
		"type": "dict",
		"required":
		["version", "resources", "functions", "equipment", "upgrades", "cosmetics", "missions"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"note": text,
			"resources": _with_values(by_name, resource),
			"functions": _with_values(by_name, function),
			"equipment":
			_with_values(by_name, {"type": "dict", "max": 4, "key_max": 16, "values": text}),
			"upgrades": _with_values(by_name, upgrade),
			"cosmetics": _with_values(by_name, cosmetic),
			"missions":
			_with_values(by_name, {"type": "dict", "max": 8, "key_max": 32, "values": amounts}),
		},
	}


static func _with_values(base: Dictionary, values: Dictionary) -> Dictionary:
	var out := base.duplicate()
	out["values"] = values
	return out
