class_name HllSocialData
extends RefCounted
## The data behind keepsakes, trust, mentors, story tokens and feedback lines
## (game/data/social/*.json, D160 to D163). Each file is checked for shape, ranges and
## references between files. A data set with `problems` is never used.
##
## Every text lives in the data next to the thing it names. `texts` maps the localization key
## of each text to its source text; `text` reads the current language and falls back to the
## source. Keys: social.keepsake.<id>.<field>, social.callback.<id>.<field>,
## social.trust.<type>.<field>, social.gate.<id>.<field>, social.cause.<id>, social.lesson.<id>,
## social.mentor.<id>.<field>, social.goal.<id>, social.reason.<n>, social.token.<id>.<field>
## and social.line.<situation>.<part>.

const DIR: String = "res://game/data/social/"
const FILE_NAMES: Array[String] = ["keepsakes", "trust", "mentors", "tokens", "texts"]
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const USE_RESTORE: StringName = &"restore_memory"
const USE_CALLBACK: StringName = &"unlock_callback"
const USE_BOND: StringName = &"boost_bond"
const USES: Array[StringName] = [USE_RESTORE, USE_CALLBACK, USE_BOND]
const EFFECT_FORCE: StringName = &"force_storylet"
const EFFECT_REROLL: StringName = &"reroll"
const EFFECT_CALL: StringName = &"call_mentor"
const EFFECTS: Array[StringName] = [EFFECT_FORCE, EFFECT_REROLL, EFFECT_CALL]
const ROLES: Array[StringName] = [&"baby", &"parent", &"dog", &"neighbour"]
const ASSISTS: Array[StringName] = [&"shield", &"heal", &"damage", &"distract"]
const PHASE_NAMES: Dictionary = {
	"day": Phase.Id.DAY,
	"sunset": Phase.Id.SUNSET,
	"night": Phase.Id.NIGHT,
	"dawn": Phase.Id.DAWN,
	"result": Phase.Id.RESULT,
}
const PHRASES: Array[String] = [
	"need_min",
	"need_max",
	"reason_line",
	"tier_line",
	"gate_open",
	"gate_closed",
	"drift_decay",
	"drift_heal",
]
const EXTRA_EVENT_TYPES: Array[StringName] = [
	&"secret_found",
	&"boss_defeated",
	&"helped_neighbour",
	&"trust_gate_opened",
	&"chaos_caused",
]
## The situations the code asks for, with the arguments it passes for each.
const REQUIRED_LINES: Dictionary = {
	"keepsake_made": ["thing"],
	"keepsake_restore": ["thing"],
	"keepsake_callback": ["thing"],
	"keepsake_bond": ["thing", "a", "b"],
	"keepsake_heirloom": ["thing"],
	"keepsake_spent": ["thing"],
	"refused": ["reason"],
	"trust_up": ["a", "b", "cause", "delta"],
	"trust_down": ["a", "b", "cause", "delta"],
	"gate_open": ["a", "b", "gate"],
	"gate_close": ["a", "b", "gate"],
	"mentor_adopted": ["mentor", "archetype"],
	"mentor_taught": ["mentor", "lesson", "mentee"],
	"mentor_quest": ["mentor", "goal", "reason"],
	"mentor_quest_done": ["mentor"],
	"mentor_quest_failed": ["mentor"],
	"mentor_assist": ["mentor", "help"],
	"mentor_fade": ["mentor"],
	"token_earned": ["amount", "cause"],
	"token_force": ["storylet"],
	"token_reroll": [],
	"token_call": ["mentor"],
}

var problems: Array[String] = []
var keepsakes: Dictionary = {}
var trust: Dictionary = {}
var mentors: Dictionary = {}
var tokens: Dictionary = {}
var lines: Dictionary = {}
## localization key -> source text.
var texts: Dictionary = {}


## Reads the shipped files. Any file that cannot be read as a JSON object is a problem.
static func load_default() -> HllSocialData:
	var raw: Dictionary = {}
	var failures: Array[String] = []
	for name: String in FILE_NAMES:
		var path := "%s%s.json" % [DIR, name]
		var text := FileAccess.get_file_as_string(path)
		var json := JSON.new()
		if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
			failures.append("%s cannot be read as a JSON object" % path)
			continue
		raw[name] = HllSaveCodec.revive(json.data)
	var data := from_dicts(raw)
	data.problems.append_array(failures)
	return data


## Builds the data from `{"keepsakes": {...}, "trust": {...}, "mentors": {...}, "tokens":
## {...}, "texts": {...}}`. Tests use this to try variants.
static func from_dicts(raw: Dictionary) -> HllSocialData:
	var data := HllSocialData.new()
	for name: String in FILE_NAMES:
		if not raw.has(name) or not raw[name] is Dictionary:
			data.problems.append("%s data is missing" % name)
			return data
	data.keepsakes = (raw["keepsakes"] as Dictionary).duplicate(true)
	data.trust = (raw["trust"] as Dictionary).duplicate(true)
	data.mentors = (raw["mentors"] as Dictionary).duplicate(true)
	data.tokens = (raw["tokens"] as Dictionary).duplicate(true)
	data.lines = (raw["texts"] as Dictionary).duplicate(true)
	data._load()
	return data


func is_valid() -> bool:
	return problems.is_empty()


## The text of a localization key in the current language, or its source text.
func text(key: String) -> String:
	return HllContent.locale().text(key, String(texts.get(key, key)))


## The text of a key with each {name} replaced by the matching entry of `args`.
func fill(key: String, args: Dictionary = {}) -> String:
	return expand(text(key), args)


static func expand(template: String, args: Dictionary) -> String:
	var out := template
	for name: Variant in args:
		out = out.replace("{%s}" % name, str(args[name]))
	return out


## Problems of this data against the memory rules: every memory kind a keepsake or callback
## names must exist.
func problems_with(rules: HllMemoryRules) -> Array[String]:
	var out: Array[String] = []
	var kinds: Dictionary = keepsakes["kinds"]
	for id: String in kinds:
		for memory_kind: String in (kinds[id] as Dictionary)["memory_kinds"]:
			if not rules.has_kind(StringName(memory_kind)):
				out.append("keepsake %s: unknown memory kind %s" % [id, memory_kind])
	for callback: Dictionary in keepsakes["callbacks"]:
		for memory_kind: String in callback["memory_kinds"]:
			if not rules.has_kind(StringName(memory_kind)):
				out.append("callback %s: unknown memory kind %s" % [callback["id"], memory_kind])
	return out


## Every key of the base-language catalogue this data calls for, with its source text.
func catalogue() -> Dictionary:
	return texts.duplicate()


# --- loading -----------------------------------------------------------------------


func _load() -> void:
	_check(keepsakes, _keepsake_schema(), "keepsakes")
	_check(trust, _trust_schema(), "trust")
	_check(mentors, _mentor_schema(), "mentors")
	_check(tokens, _token_schema(), "tokens")
	_check(lines, _lines_schema(), "texts")
	if not problems.is_empty():
		return
	_check_keepsakes()
	_check_trust()
	_check_mentors()
	_check_tokens()
	_check_lines()
	if problems.is_empty():
		_collect_texts()


func _check(raw: Dictionary, spec: Dictionary, name: String) -> void:
	var problem := HllSchema.validate(raw, spec, name)
	if not problem.is_empty():
		problems.append(problem)


func _check_keepsakes() -> void:
	var kinds: Dictionary = keepsakes["kinds"]
	var seen: Dictionary = {}
	for id: String in kinds:
		var kind: Dictionary = kinds[id]
		_expect_id(id, "keepsake kind")
		_expect_known(kind["uses"], USES, "keepsake %s use" % id)
		var heirloom: Dictionary = kind["heirloom"]
		for use: String in heirloom["uses"]:
			if not (kind["uses"] as Array).has(use):
				problems.append("keepsake %s: heirloom use %s is not a use of the kind" % [id, use])
		if int(heirloom["charges"]) > int(kind["charges"]):
			problems.append("keepsake %s: heirloom charges exceed the kind's charges" % id)
		if (kind["memory_kinds"] as Array).is_empty():
			problems.append("keepsake %s: needs a memory kind" % id)
	for callback: Dictionary in keepsakes["callbacks"]:
		var callback_id: String = callback["id"]
		_expect_id(callback_id, "callback")
		if seen.has(callback_id):
			problems.append("callback %s is listed twice" % callback_id)
		seen[callback_id] = true
		for kind_id: String in callback["kinds"]:
			if not kinds.has(kind_id):
				problems.append("callback %s: unknown keepsake kind %s" % [callback_id, kind_id])
	for id: String in kinds:
		var kind: Dictionary = kinds[id]
		if (kind["uses"] as Array).has(String(USE_CALLBACK)) and callback_ids_for(id).is_empty():
			problems.append("keepsake %s can unlock callbacks but none lists it" % id)


func _check_trust() -> void:
	var types: Dictionary = trust["types"]
	var pairs: Dictionary = trust["pairs"]
	var gates_seen: Dictionary = {}
	for type_id: String in pairs:
		if not types.has(type_id):
			problems.append("trust: pair %s has no type" % type_id)
		_expect_known(pairs[type_id], ROLES, "trust pair %s role" % type_id)
		var roles: Array = pairs[type_id]
		var sorted_roles := roles.duplicate()
		sorted_roles.sort()
		if sorted_roles != roles:
			problems.append("trust: pair %s roles must be sorted by name" % type_id)
	for type_id: String in types:
		if not pairs.has(type_id):
			problems.append("trust: type %s has no pair of roles" % type_id)
		_check_trust_type(type_id, types[type_id], gates_seen)
	var causes: Dictionary = trust["causes"]
	var served: Dictionary = {}
	for cause_id: String in causes:
		var cause: Dictionary = causes[cause_id]
		if int(cause["delta"]) == 0:
			problems.append("trust cause %s changes nothing" % cause_id)
		if int(cause["daily_cap"]) < absi(int(cause["delta"])):
			problems.append("trust cause %s: daily cap is below one change" % cause_id)
		for type_id: String in cause["types"]:
			served[type_id] = true
			if not types.has(type_id):
				problems.append("trust cause %s: unknown type %s" % [cause_id, type_id])
	for type_id: String in types:
		if not served.has(type_id):
			problems.append("trust: no cause can change %s" % type_id)


func _check_trust_type(type_id: String, entry: Dictionary, gates_seen: Dictionary) -> void:
	var previous := -1
	for tier: Dictionary in entry["tiers"]:
		if int(tier["min"]) <= previous:
			problems.append("trust %s: tiers must rise" % type_id)
		previous = int(tier["min"])
	if int((entry["tiers"] as Array)[0]["min"]) != 0:
		problems.append("trust %s: the first tier must start at 0" % type_id)
	for gate: Dictionary in entry["gates"]:
		var gate_id: String = gate["id"]
		if gates_seen.has(gate_id):
			problems.append("trust gate %s is used twice" % gate_id)
		gates_seen[gate_id] = true
		if not gate.has("min") and not gate.has("max"):
			problems.append("trust gate %s needs a min or a max" % gate_id)
		if gate.has("min") and gate.has("max") and int(gate["min"]) > int(gate["max"]):
			problems.append("trust gate %s: min is above max" % gate_id)
	var margin := int(entry["gate_margin"])
	if margin >= 30:
		problems.append("trust %s: gate margin is too wide" % type_id)
	if int(entry["start"]) < 0 or int(entry["start"]) > 100:
		problems.append("trust %s: start is out of range" % type_id)


func _check_mentors() -> void:
	var lessons: Dictionary = mentors["lessons"]
	var archetypes: Dictionary = mentors["archetypes"]
	for id: String in archetypes:
		var entry: Dictionary = archetypes[id]
		for lesson: String in entry["teaches"]:
			if not lessons.has(lesson):
				problems.append("mentor %s teaches unknown lesson %s" % [id, lesson])
		var assist: Dictionary = entry["assist"]
		if not ASSISTS.has(StringName(assist["kind"] as String)):
			problems.append("mentor %s: unknown assist kind %s" % [id, assist["kind"]])
		if int(assist["base"]) > int(assist["cap"]):
			problems.append("mentor %s: assist base is above its cap" % id)
	var event_types := event_types()
	var goals: Dictionary = mentors["quest_goals"]
	for id: String in goals:
		var goal: Dictionary = goals[id]
		if not event_types.has(StringName(goal["event"] as String)):
			problems.append("quest goal %s: unknown event %s" % [id, goal["event"]])
		if int(goal["min"]) > int(goal["max"]):
			problems.append("quest goal %s: min is above max" % id)
		if not (goal["text"] as String).contains("{n}"):
			problems.append("quest goal %s: the text must show {n}" % id)
	var rewards: Array = (mentors["quest_rewards"] as Dictionary)["tokens"]
	if int(rewards[0]) > int(rewards[1]):
		problems.append("mentors: quest token reward range is reversed")
	if float((mentors["strength"] as Dictionary)["call_min"]) > 1.0:
		problems.append("mentors: call_min is above 1")


func _check_tokens() -> void:
	var cap := int(tokens["balance_cap"])
	if int(tokens["daily_earn_cap"]) > cap:
		problems.append("tokens: daily earn cap is above the balance cap")
	var event_types := event_types()
	var earn: Dictionary = tokens["earn"]
	for id: String in earn:
		var rule: Dictionary = earn[id]
		if not event_types.has(StringName(rule["event"] as String)):
			problems.append("token rule %s: unknown event %s" % [id, rule["event"]])
		if int(rule["amount"]) > int(tokens["daily_earn_cap"]):
			problems.append("token rule %s pays more than the daily cap" % id)
	var spend: Dictionary = tokens["spend"]
	var effects: Dictionary = {}
	for id: String in spend:
		var entry: Dictionary = spend[id]
		effects[String(entry["effect"])] = true
		if not EFFECTS.has(StringName(entry["effect"] as String)):
			problems.append("token spend %s: unknown effect %s" % [id, entry["effect"]])
		if int(entry["cost"]) > cap:
			problems.append("token spend %s costs more than the balance cap" % id)
		for phase: String in entry["phases"]:
			if not PHASE_NAMES.has(phase):
				problems.append("token spend %s: unknown phase %s" % [id, phase])
	for effect: StringName in EFFECTS:
		if not effects.has(String(effect)):
			problems.append("tokens: no spend has the effect %s" % effect)


func _check_lines() -> void:
	var situations: Dictionary = lines["situations"]
	for id: String in REQUIRED_LINES:
		if not situations.has(id):
			problems.append("texts: situation %s is missing" % id)
			continue
		var wanted: Array = REQUIRED_LINES[id]
		var given: Array = (situations[id] as Dictionary)["args"]
		if given != wanted:
			problems.append("texts: situation %s must take %s" % [id, wanted])
	for id: String in situations:
		if not REQUIRED_LINES.has(id):
			problems.append("texts: situation %s is not used by the game" % id)
			continue
		var situation: Dictionary = situations[id]
		var slots: Dictionary = situation["slots"]
		var known: Dictionary = {}
		for name: String in slots:
			known[name] = true
		for name: String in situation["args"]:
			known[name] = true
		for template: String in situation["templates"]:
			for name: String in placeholders(template):
				if not known.has(name):
					problems.append("texts: %s uses unknown {%s}" % [id, name])
		for name: String in slots:
			if (slots[name] as Array).is_empty():
				problems.append("texts: slot %s of %s has no parts" % [id, name])
			if not _template_uses(situation["templates"], name):
				problems.append("texts: slot %s of %s is never used" % [id, name])
		if int(lines["seen_per_situation"]) < 1:
			problems.append("texts: seen_per_situation must be at least 1")


func _template_uses(templates: Array, slot: String) -> bool:
	for template: String in templates:
		if placeholders(template).has(slot):
			return true
	return false


## The {names} a template uses.
static func placeholders(template: String) -> Array[String]:
	var out: Array[String] = []
	for found in RegEx.create_from_string("\\{([a-z_]+)\\}").search_all(template):
		out.append(found.get_string(1))
	return out


## Every event type the social systems read: the memory events plus their own.
static func event_types() -> Array[StringName]:
	var out: Array[StringName] = []
	out.append_array(HllMemoryRules.EVENT_TYPES)
	out.append_array(EXTRA_EVENT_TYPES)
	return out


func _expect_id(id: String, what: String) -> void:
	if RegEx.create_from_string(ID_PATTERN).search(id) == null:
		problems.append("%s '%s' is not a valid id" % [what, id])


func _expect_known(values: Array, allowed: Array[StringName], what: String) -> void:
	for value: Variant in values:
		if not allowed.has(StringName(str(value))):
			problems.append("%s '%s' is not known" % [what, value])


func callback_ids_for(kind: String) -> Array[String]:
	var out: Array[String] = []
	for callback: Dictionary in keepsakes["callbacks"]:
		if (callback["kinds"] as Array).has(kind):
			out.append(callback["id"])
	return out


func _collect_texts() -> void:
	var kinds: Dictionary = keepsakes["kinds"]
	for id: String in kinds:
		var kind: Dictionary = kinds[id]
		texts["social.keepsake.%s.name" % id] = kind["name"]
		texts["social.keepsake.%s.flavor" % id] = kind["flavor"]
		for i in (kind["nick_adjectives"] as Array).size():
			texts["social.keepsake.%s.adj.%d" % [id, i]] = kind["nick_adjectives"][i]
		for i in (kind["nick_nouns"] as Array).size():
			texts["social.keepsake.%s.noun.%d" % [id, i]] = kind["nick_nouns"][i]
	for callback: Dictionary in keepsakes["callbacks"]:
		texts["social.callback.%s.name" % callback["id"]] = callback["name"]
		texts["social.callback.%s.text" % callback["id"]] = callback["text"]
	var types: Dictionary = trust["types"]
	for type_id: String in types:
		var entry: Dictionary = types[type_id]
		texts["social.trust.%s.name" % type_id] = entry["name"]
		for tier: Dictionary in entry["tiers"]:
			texts["social.trust.%s.tier.%s" % [type_id, tier["id"]]] = tier["text"]
		for gate: Dictionary in entry["gates"]:
			texts["social.gate.%s.name" % gate["id"]] = gate["name"]
			texts["social.gate.%s.open" % gate["id"]] = gate["open"]
			texts["social.gate.%s.closed" % gate["id"]] = gate["closed"]
	var causes: Dictionary = trust["causes"]
	for id: String in causes:
		texts["social.cause.%s" % id] = (causes[id] as Dictionary)["text"]
	for id: String in PHRASES:
		texts["social.trust.phrase.%s" % id] = (trust["phrases"] as Dictionary)[id]
	_collect_mentor_texts()
	_collect_token_texts()
	_collect_line_texts()


func _collect_mentor_texts() -> void:
	var lessons: Dictionary = mentors["lessons"]
	for id: String in lessons:
		texts["social.lesson.%s" % id] = (lessons[id] as Dictionary)["name"]
	var archetypes: Dictionary = mentors["archetypes"]
	for id: String in archetypes:
		texts["social.mentor.%s.name" % id] = (archetypes[id] as Dictionary)["name"]
		texts["social.mentor.%s.quote" % id] = (archetypes[id] as Dictionary)["quote"]
		texts["social.mentor.%s.assist" % id] = ((
			(archetypes[id] as Dictionary)["assist"] as Dictionary
		)["text"])
	var goals: Dictionary = mentors["quest_goals"]
	for id: String in goals:
		texts["social.goal.%s" % id] = (goals[id] as Dictionary)["text"]
	var reasons: Array = mentors["quest_reasons"]
	for i in reasons.size():
		texts["social.reason.%d" % i] = reasons[i]


func _collect_token_texts() -> void:
	var earn: Dictionary = tokens["earn"]
	for id: String in earn:
		texts["social.token.%s.text" % id] = (earn[id] as Dictionary)["text"]
	var spend: Dictionary = tokens["spend"]
	for id: String in spend:
		texts["social.token.%s.name" % id] = (spend[id] as Dictionary)["name"]
		texts["social.token.%s.use" % id] = (spend[id] as Dictionary)["use"]


func _collect_line_texts() -> void:
	var situations: Dictionary = lines["situations"]
	for id: String in situations:
		var situation: Dictionary = situations[id]
		var templates: Array = situation["templates"]
		for i in templates.size():
			texts["social.line.%s.t%d" % [id, i]] = templates[i]
		var slots: Dictionary = situation["slots"]
		for name: String in slots:
			var parts: Array = slots[name]
			for i in parts.size():
				texts["social.line.%s.%s.%d" % [id, name, i]] = parts[i]


# --- schemas -----------------------------------------------------------------------


static func _id() -> Dictionary:
	return {"type": "string", "pattern": ID_PATTERN}


static func _words(max_length: int = 200) -> Dictionary:
	return {"type": "string", "min": 1, "max": max_length}


static func _ids(max_count: int = 32) -> Dictionary:
	return {"type": "array", "max": max_count, "items": _id()}


static func _texts(max_count: int = 16, max_length: int = 80) -> Dictionary:
	return {"type": "array", "min": 1, "max": max_count, "items": _words(max_length)}


static func _count(low: int, high: int) -> Dictionary:
	return {"type": "int", "min": low, "max": high}


static func _fraction() -> Dictionary:
	return {"type": "number", "min": 0.0, "max": 1.0}


static func _keepsake_schema() -> Dictionary:
	var kind := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"name",
			"flavor",
			"memory_kinds",
			"min_strength",
			"charges",
			"cooldown_days",
			"uses",
			"bond_boost",
			"nick_adjectives",
			"nick_nouns",
			"heirloom"
		],
		"fields":
		{
			"name": _words(60),
			"flavor": _words(),
			"memory_kinds": _ids(8),
			"min_strength": _fraction(),
			"charges": _count(1, 20),
			"cooldown_days": _count(0, 30),
			"uses": _ids(3),
			"bond_boost": _count(1, 30),
			"nick_adjectives": _texts(),
			"nick_nouns": _texts(),
			"heirloom":
			{
				"type": "dict",
				"strict": true,
				"required": ["uses", "charges", "scale", "weight"],
				"fields":
				{
					"uses": _ids(3),
					"charges": _count(0, 20),
					"scale": _fraction(),
					"weight": _count(0, 20),
				},
			},
		},
	}
	var callback := {
		"type": "dict",
		"strict": true,
		"required": ["id", "kinds", "memory_kinds", "name", "text"],
		"fields":
		{
			"id": _id(),
			"kinds": _ids(8),
			"memory_kinds": _ids(8),
			"name": _words(60),
			"text": _words(),
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["version", "limits", "kinds", "callbacks"],
		"fields":
		{
			"version": _count(1, 1),
			"note": _words(400),
			"limits":
			{
				"type": "dict",
				"strict": true,
				"required":
				[
					"max_held",
					"max_uses_per_day",
					"event_window_days",
					"max_heirlooms",
					"heirlooms_per_generation"
				],
				"fields":
				{
					"max_held": _count(1, 64),
					"max_uses_per_day": _count(1, 20),
					"event_window_days": _count(1, 60),
					"max_heirlooms": _count(0, 32),
					"heirlooms_per_generation": _count(0, 16),
				},
			},
			"kinds": {"type": "dict", "max": 16, "key_max": 64, "values": kind},
			"callbacks": {"type": "array", "max": 64, "items": callback},
		},
	}


static func _phrase_fields() -> Dictionary:
	var out: Dictionary = {}
	for name in PHRASES:
		out[name] = _words()
	return out


static func _trust_schema() -> Dictionary:
	var tier := {
		"type": "dict",
		"strict": true,
		"required": ["id", "min", "text"],
		"fields": {"id": _id(), "min": _count(0, 100), "text": _words()},
	}
	var gate := {
		"type": "dict",
		"strict": true,
		"required": ["id", "name", "open", "closed"],
		"fields":
		{
			"id": _id(),
			"min": _count(0, 100),
			"max": _count(0, 100),
			"name": _words(60),
			"open": _words(),
			"closed": _words(),
		},
	}
	var entry := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"name",
			"start",
			"rest",
			"grace_days",
			"decay_per_day",
			"heal_per_day",
			"keep_ratio",
			"gate_margin",
			"tiers",
			"gates"
		],
		"fields":
		{
			"name": _words(60),
			"start": _count(0, 100),
			"rest": _count(0, 100),
			"grace_days": _count(0, 60),
			"decay_per_day": _count(0, 20),
			"heal_per_day": _count(0, 20),
			"keep_ratio": _fraction(),
			"gate_margin": _count(0, 30),
			"tiers": {"type": "array", "min": 1, "max": 8, "items": tier},
			"gates": {"type": "array", "max": 8, "items": gate},
		},
	}
	var cause := {
		"type": "dict",
		"strict": true,
		"required": ["text", "delta", "types", "daily_cap"],
		"fields":
		{
			"text": _words(80),
			"delta": _count(-50, 50),
			"types": _ids(8),
			"daily_cap": _count(1, 100),
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"max_relations",
			"phrases",
			"reasons_kept",
			"event_window_days",
			"pairs",
			"types",
			"causes"
		],
		"fields":
		{
			"version": _count(1, 1),
			"note": _words(400),
			"max_relations": _count(1, 256),
			"phrases":
			{
				"type": "dict",
				"strict": true,
				"required": PHRASES,
				"fields": _phrase_fields(),
			},
			"reasons_kept": _count(1, 20),
			"event_window_days": _count(1, 60),
			"pairs": {"type": "dict", "max": 16, "key_max": 64, "values": _ids(2)},
			"types": {"type": "dict", "max": 16, "key_max": 64, "values": entry},
			"causes": {"type": "dict", "max": 64, "key_max": 64, "values": cause},
		},
	}


static func _mentor_schema() -> Dictionary:
	var lesson := {
		"type": "dict",
		"strict": true,
		"required": ["name", "min_strength", "cooldown_days", "quality"],
		"fields":
		{
			"name": _words(60),
			"min_strength": _fraction(),
			"cooldown_days": _count(0, 30),
			"quality": _id(),
		},
	}
	var archetype := {
		"type": "dict",
		"strict": true,
		"required": ["name", "teaches", "assist", "quote"],
		"fields":
		{
			"name": _words(60),
			"teaches": _ids(8),
			"quote": _words(),
			"assist":
			{
				"type": "dict",
				"strict": true,
				"required": ["kind", "base", "per_strength", "cap", "text"],
				"fields":
				{
					"text": _words(100),
					"kind": _id(),
					"base": _count(0, 50),
					"per_strength": _count(0, 50),
					"cap": _count(1, 50),
				},
			},
		},
	}
	var goal := {
		"type": "dict",
		"strict": true,
		"required": ["event", "match", "min", "max", "text"],
		"fields":
		{
			"event": _id(),
			"match": {"type": "dict", "max": 4, "key_max": 32, "values": {"type": "value"}},
			"min": _count(1, 10),
			"max": _count(1, 10),
			"text": _words(),
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"limits",
			"fade",
			"strength",
			"lessons",
			"archetypes",
			"quest_goals",
			"quest_reasons",
			"quest_rewards"
		],
		"fields":
		{
			"version": _count(1, 1),
			"note": _words(400),
			"limits":
			{
				"type": "dict",
				"strict": true,
				"required":
				[
					"max_mentors",
					"max_active_quests",
					"quest_days",
					"max_lesson_level",
					"free_assists_per_battle",
					"max_assists_per_battle",
					"event_window_days"
				],
				"fields":
				{
					"free_assists_per_battle": _count(0, 8),
					"max_mentors": _count(1, 16),
					"max_active_quests": _count(1, 8),
					"quest_days": _count(1, 30),
					"max_lesson_level": _count(1, 9),
					"max_assists_per_battle": _count(1, 8),
					"event_window_days": _count(1, 60),
				},
			},
			"fade":
			{
				"type": "dict",
				"strict": true,
				"required": ["per_season", "bond_shield", "floor", "active_min"],
				"fields":
				{
					"per_season": _count(0, 100),
					"bond_shield": _fraction(),
					"floor": _count(0, 100),
					"active_min": _count(0, 100),
				},
			},
			"strength":
			{
				"type": "dict",
				"strict": true,
				"required": ["bond_weight", "presence_weight", "call_min"],
				"fields":
				{
					"bond_weight": _fraction(),
					"presence_weight": _fraction(),
					"call_min": _fraction(),
				},
			},
			"lessons": {"type": "dict", "max": 32, "key_max": 64, "values": lesson},
			"archetypes": {"type": "dict", "max": 16, "key_max": 64, "values": archetype},
			"quest_goals": {"type": "dict", "max": 32, "key_max": 64, "values": goal},
			"quest_reasons": _texts(32),
			"quest_rewards":
			{
				"type": "dict",
				"strict": true,
				"required": ["tokens", "bond"],
				"fields":
				{
					"tokens": {"type": "array", "min": 2, "max": 2, "items": _count(0, 9)},
					"bond": _count(0, 30),
				},
			},
		},
	}


static func _token_schema() -> Dictionary:
	var rule := {
		"type": "dict",
		"strict": true,
		"required": ["event", "match", "amount", "once_per", "text"],
		"fields":
		{
			"event": _id(),
			"match": {"type": "dict", "max": 4, "key_max": 32, "values": {"type": "value"}},
			"amount": _count(1, 9),
			"once_per": _words(64),
			"text": _words(80),
		},
	}
	var spend := {
		"type": "dict",
		"strict": true,
		"required": ["name", "use", "cost", "per_day", "per_generation", "phases", "effect"],
		"fields":
		{
			"name": _words(60),
			"use": _words(),
			"cost": _count(1, 9),
			"per_day": _count(1, 20),
			"per_generation": _count(1, 200),
			"phases": _ids(5),
			"effect": _id(),
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"balance_cap",
			"daily_earn_cap",
			"max_earn_keys",
			"event_window_days",
			"earn",
			"spend"
		],
		"fields":
		{
			"version": _count(1, 1),
			"note": _words(400),
			"balance_cap": _count(1, 99),
			"daily_earn_cap": _count(1, 99),
			"max_earn_keys": _count(1, 1024),
			"event_window_days": _count(1, 60),
			"earn": {"type": "dict", "max": 32, "key_max": 64, "values": rule},
			"spend": {"type": "dict", "max": 16, "key_max": 64, "values": spend},
		},
	}


static func _lines_schema() -> Dictionary:
	var situation := {
		"type": "dict",
		"strict": true,
		"required": ["args", "templates", "slots"],
		"fields":
		{
			"args": {"type": "array", "max": 8, "items": _id()},
			"templates": _texts(8, 160),
			"slots": {"type": "dict", "max": 6, "key_max": 32, "values": _texts(12)},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["version", "seen_per_situation", "situations"],
		"fields":
		{
			"version": _count(1, 1),
			"note": _words(400),
			"seen_per_situation": _count(1, 256),
			"situations": {"type": "dict", "max": 64, "key_max": 64, "values": situation},
		},
	}
