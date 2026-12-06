class_name HllDiscoveryTree
extends RefCounted
## The discovery tree (D191). Rooms, areas, verbs, recipes, fight types and bosses open
## when the party has done enough of what a rule asks for: `record(event, amount)` adds
## to a counter and opens every rule whose event count and prerequisites are met. Days
## passing never open anything by themselves.
##
## Only events some rule names are counted, so a client or a bug cannot grow the
## counters without bound. The host calls `record`; clients only ask the host.

const MAX_COUNT: int = 100000
const MAX_STEP: int = 10
const START_CAUSE: String = "the party starts here"
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

var unlocks: HllUnlocks
## event id -> times it happened, 0..MAX_COUNT
var counters: Dictionary = {}

var _rules: Dictionary = {}
var _by_event: Dictionary = {}
var _event_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)


## What `record` produced. `discoveries` holds {id, category, name, cause, message}.
class Outcome:
	extends RefCounted
	var error: String = ""
	var discoveries: Array[Dictionary] = []

	func ok() -> bool:
		return error.is_empty()


func _init(p_unlocks: HllUnlocks, rules: Array[HllUnlockRule]) -> void:
	unlocks = p_unlocks
	for rule in rules:
		_rules[rule.id] = rule
		if not rule.starting and rule.event != &"":
			if not _by_event.has(rule.event):
				_by_event[rule.event] = [] as Array[StringName]
			(_by_event[rule.event] as Array[StringName]).append(rule.id)
	for event: StringName in _by_event:
		(_by_event[event] as Array[StringName]).sort_custom(_less)


static func from_registry(registry: HllRegistry, p_unlocks: HllUnlocks) -> HllDiscoveryTree:
	var rules: Array[HllUnlockRule] = []
	for id in registry.ids(HllWorldContent.KIND_UNLOCK):
		rules.append(registry.get_resource(HllWorldContent.KIND_UNLOCK, id) as HllUnlockRule)
	return HllDiscoveryTree.new(p_unlocks, rules)


func has_rule(id: StringName) -> bool:
	return _rules.has(id)


func rule(id: StringName) -> HllUnlockRule:
	return _rules.get(id) as HllUnlockRule


## Every event some rule counts, sorted.
func events() -> Array[StringName]:
	var out: Array[StringName] = []
	for event: StringName in _by_event:
		out.append(event)
	out.sort_custom(_less)
	return out


func has_event(event: StringName) -> bool:
	return _by_event.has(event)


## Opens the rules that start open. Safe to call again.
func grant_starting(day: int = 0) -> Outcome:
	var out := Outcome.new()
	unlocks.day = day
	var ids: Array[StringName] = []
	for id: StringName in _rules:
		if (_rules[id] as HllUnlockRule).starting:
			ids.append(id)
	ids.sort_custom(_less)
	for id in ids:
		if not unlocks.is_unlocked(id) and unlocks.grant(id, START_CAUSE):
			out.discoveries.append(_discovery(_rules[id], START_CAUSE))
	return out


## Why `event` with `amount` is refused, or "".
func check_event(event: StringName, amount: int) -> String:
	if _event_pattern.search(String(event)) == null:
		return "event '%s' is not lower snake case" % event
	if not _by_event.has(event):
		return "no discovery counts the event '%s'" % event
	if amount < 1 or amount > MAX_STEP:
		return "amount must be between 1 and %d" % MAX_STEP
	return ""


## Counts what the party did and opens whatever that unlocks. A refused event changes
## nothing.
func record(event: StringName, amount: int = 1, day: int = 0) -> Outcome:
	var out := Outcome.new()
	out.error = check_event(event, amount)
	if not out.ok():
		return out
	counters[event] = mini(int(counters.get(event, 0)) + amount, MAX_COUNT)
	out.discoveries = refresh(day)
	return out


## Opens every rule that is ready: its event count reached and its prerequisites open.
## Opening one can make the next ready, so this repeats until nothing changes.
func refresh(day: int = 0) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	unlocks.day = day
	var ids: Array[StringName] = []
	for id: StringName in _rules:
		ids.append(id)
	ids.sort_custom(_less)
	var changed: bool = true
	while changed:
		changed = false
		for id in ids:
			var item: HllUnlockRule = _rules[id]
			if not _ready(item):
				continue
			var cause := _cause(item)
			if unlocks.grant(id, cause):
				found.append(_discovery(item, cause))
				changed = true
	return found


## How far the party is from opening `id`: {known, open, event, have, need, missing}.
## `missing` lists prerequisites that are still closed.
func progress(id: StringName) -> Dictionary:
	if not _rules.has(id):
		return {"known": false, "open": unlocks.is_unlocked(id)}
	var item: HllUnlockRule = _rules[id]
	var missing: Array[StringName] = []
	for need: StringName in item.requires:
		if not unlocks.is_unlocked(need):
			missing.append(need)
	return {
		"known": true,
		"open": unlocks.is_unlocked(id),
		"event": item.event,
		"have": int(counters.get(item.event, 0)),
		"need": item.count,
		"missing": missing,
	}


## The sentence shown when `id` opens.
func message_for(id: StringName, cause: String) -> String:
	var item: HllUnlockRule = _rules.get(id)
	var label := String(id)
	if item != null:
		label = HllWorldContent.text(HllWorldContent.KIND_UNLOCK, id, "name", item.display_name)
	return HllContent.ui_text("world.discovered") % [label, cause]


# --- saving -------------------------------------------------------------------------


func to_dict() -> Dictionary:
	return counters.duplicate()


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"key_max": 64,
		"max": 256,
		"values": {"type": "int", "min": 0, "max": MAX_COUNT},
	}


## Replaces the counters with `data`. Events no rule counts are dropped, so old saves
## survive a content change. Returns "" or the problem; on a problem nothing changes.
func load_dict(data: Variant) -> String:
	var problem := HllSchema.validate(data, schema(), "$.counters")
	if not problem.is_empty():
		return problem
	var loaded: Dictionary = {}
	for key: Variant in data:
		if _by_event.has(StringName(key)):
			loaded[StringName(key)] = int(data[key])
	counters = loaded
	return ""


# --- internals ----------------------------------------------------------------------


func _ready(item: HllUnlockRule) -> bool:
	if item.starting or item.event == &"" or unlocks.is_unlocked(item.id):
		return false
	if int(counters.get(item.event, 0)) < item.count:
		return false
	for need: StringName in item.requires:
		if not unlocks.is_unlocked(need):
			return false
	return true


func _cause(item: HllUnlockRule) -> String:
	var text := HllWorldContent.text(HllWorldContent.KIND_UNLOCK, item.id, "reason", item.reason)
	return text.replace(HllUnlockRule.COUNT_TOKEN, str(item.count))


func _discovery(item: HllUnlockRule, cause: String) -> Dictionary:
	return {
		"id": item.id,
		"category": item.category,
		"name":
		HllWorldContent.text(HllWorldContent.KIND_UNLOCK, item.id, "name", item.display_name),
		"cause": cause,
		"message": message_for(item.id, cause),
	}


static func _less(a: StringName, b: StringName) -> bool:
	return String(a) < String(b)
