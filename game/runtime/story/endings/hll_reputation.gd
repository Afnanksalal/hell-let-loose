class_name HllReputation
extends RefCounted
## What the world thinks of the party, built only from what the party did. The host owns
## it. Household, battle and story code report triggers through `observe` (or a client
## request through `handle_request`); each one is checked and either moves the actor's
## axes, tags and deeds, or is refused with a status and changes nothing.
##
## Rules a recorded action follows:
##   - the trigger must belong to a known action and the actor must be a valid id;
##   - the day may not go back; a new day resets the daily counts;
##   - one actor counts one action at most `daily_cap` times a day (then DAILY_CAP);
##   - a report with a source key already seen is a DUPLICATE (a retried battle reward
##     or a resent request counts once);
##   - every axis stays inside -1000..1000 and every count inside 0..100000;
##   - after the generation ended (`final` is set) every report is CLOSED.
##
## The party's value on an axis or tag is the average over the party, rounded, so one
## baby and six babies face the same ending thresholds.
##
## This is the campaign section "reputation": `to_dict`, `restore`, `schema` and
## `default_dict`. The ending chosen at the generation end is kept in `final`.

enum Status {
	APPLIED,
	UNKNOWN_TRIGGER,
	UNKNOWN_ACTION,
	BAD_ACTOR,
	TOO_MANY_ACTORS,
	STALE_DAY,
	BAD_DAY,
	DAILY_CAP,
	DUPLICATE,
	BAD_KEY,
	INVALID,
	CLOSED,
}

const SECTION: String = "reputation"
const VERSION: int = 1
const MAX_ACTORS: int = 8
const MAX_DAY: int = 100000
const MAX_KEYS: int = 256
const KEY_PATTERN: String = "^[a-z0-9_.:\\-]{1,64}$"
const MAX_FINAL_LINES: int = 64
const MAX_LINE: int = 1200

var catalogue: HllEndingCatalogue
var day: int = 0
## actor id -> {"axes": {axis: int}, "tags": {tag: int}, "done": {action: int}}
var actors_data: Dictionary = {}
## "<actor>/<action>" -> count today
var today: Dictionary = {}
## Recent source keys, oldest first.
var keys: Array[String] = []
var recorded: int = 0
## Set once by HllEndingHandoff: {"ending", "generation", "lines"}. Empty before.
var final: Dictionary = {}

var _key_check: RegEx


## The answer to one report.
class Result:
	extends RefCounted
	var status: HllReputation.Status = HllReputation.Status.INVALID
	var message: String = ""
	var action: StringName = &""
	## axis id -> change applied to the actor (after clamping)
	var changes: Dictionary = {}

	func ok() -> bool:
		return status == HllReputation.Status.APPLIED


func _init(p_catalogue: HllEndingCatalogue = null) -> void:
	catalogue = p_catalogue if p_catalogue != null else HllEndingCatalogue.shared()
	_key_check = RegEx.new()
	_key_check.compile(KEY_PATTERN)


# --- reports ----------------------------------------------------------------------


## Reports that `actor` did what `trigger` names on `day`. `key` is an optional source
## key that makes the report idempotent.
func observe(trigger: StringName, actor: StringName, p_day: int, key: String = "") -> Result:
	if not catalogue.by_trigger.has(trigger):
		return _refuse(Status.UNKNOWN_TRIGGER, "unknown trigger '%s'" % trigger)
	return record(catalogue.by_trigger[trigger], actor, p_day, key)


## Reports the first trigger of `triggers` that an action owns, most specific first
## (for example "household.take.cookie" then "household.take").
func observe_any(
	triggers: Array[StringName], actor: StringName, p_day: int, key: String = ""
) -> Result:
	for trigger in triggers:
		if catalogue.by_trigger.has(trigger):
			return observe(trigger, actor, p_day, key)
	return _refuse(Status.UNKNOWN_TRIGGER, "no known trigger in %s" % [triggers])


func record(action_id: StringName, actor: StringName, p_day: int, key: String = "") -> Result:
	var action := catalogue.action(action_id)
	if action == null:
		return _refuse(Status.UNKNOWN_ACTION, "unknown action '%s'" % action_id)
	var problem := _report_problem(actor, p_day, key)
	if problem != null:
		return problem
	var slot := "%s/%s" % [actor, action_id]
	var used := int(today.get(slot, 0)) if p_day == day else 0
	if used >= action.daily_cap:
		return _refuse(
			Status.DAILY_CAP, "%s already did that %d times today" % [actor, action.daily_cap]
		)
	if p_day > day:
		day = p_day
		today.clear()
	return _apply(action, actor, slot, key)


## A report from a client: {"trigger": String, "actor": String, "day": int, "key"?: String}.
## The shape is checked before anything is read.
func handle_request(request: Variant) -> Result:
	var problem := HllSchema.validate(HllSaveCodec.plain_data(request), request_schema())
	if not problem.is_empty():
		return _refuse(Status.INVALID, problem)
	var data: Dictionary = request
	return observe(
		StringName(str(data["trigger"])),
		StringName(str(data["actor"])),
		int(data["day"]),
		str(data.get("key", ""))
	)


static func request_schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["trigger", "actor", "day"],
		"fields":
		{
			"trigger": {"type": "string", "pattern": HllEndingRules.TRIGGER_PATTERN},
			"actor": {"type": "string", "pattern": HllEndingRules.ID_PATTERN},
			"day": {"type": "int", "min": 0, "max": MAX_DAY},
			"key": {"type": "string", "pattern": KEY_PATTERN},
		},
	}


func _report_problem(actor: StringName, p_day: int, key: String) -> Result:
	if not final.is_empty():
		return _refuse(Status.CLOSED, "this generation has ended")
	if not HllEndingRules.is_id(String(actor)):
		return _refuse(Status.BAD_ACTOR, "actor '%s' is not a valid id" % actor)
	if not actors_data.has(actor) and actors_data.size() >= MAX_ACTORS:
		return _refuse(Status.TOO_MANY_ACTORS, "at most %d actors" % MAX_ACTORS)
	return _when_problem(p_day, key)


func _when_problem(p_day: int, key: String) -> Result:
	if p_day < 0 or p_day > MAX_DAY:
		return _refuse(Status.BAD_DAY, "day %d is outside 0..%d" % [p_day, MAX_DAY])
	if p_day < day:
		return _refuse(Status.STALE_DAY, "day %d is before day %d" % [p_day, day])
	if not key.is_empty() and _key_check.search(key) == null:
		return _refuse(Status.BAD_KEY, "the source key is not valid")
	if not key.is_empty() and keys.has(key):
		return _refuse(Status.DUPLICATE, "already counted")
	return null


func _apply(action: HllReputationAction, actor: StringName, slot: String, key: String) -> Result:
	var out := Result.new()
	out.status = Status.APPLIED
	out.action = action.id
	var mine := _actor(actor)
	var axes: Dictionary = mine["axes"]
	for axis_key: Variant in action.deltas:
		var axis := StringName(str(axis_key))
		var before := int(axes.get(axis, 0))
		axes[axis] = HllEndingRules.clamp_axis(before + int(action.deltas[axis_key]))
		out.changes[axis] = int(axes[axis]) - before
	var own: Dictionary = mine["tags"]
	for tag in action.tags:
		own[tag] = HllEndingRules.clamp_count(int(own.get(tag, 0)) + 1)
	var done: Dictionary = mine["done"]
	done[action.id] = HllEndingRules.clamp_count(int(done.get(action.id, 0)) + 1)
	today[slot] = int(today.get(slot, 0)) + 1
	if not key.is_empty():
		keys.append(key)
		while keys.size() > MAX_KEYS:
			keys.remove_at(0)
	recorded = HllEndingRules.clamp_count(recorded + 1)
	return out


func _actor(actor: StringName) -> Dictionary:
	if not actors_data.has(actor):
		actors_data[actor] = {"axes": {}, "tags": {}, "done": {}}
	return actors_data[actor]


static func _refuse(status: Status, message: String) -> Result:
	var out := Result.new()
	out.status = status
	out.message = message
	return out


# --- reading ----------------------------------------------------------------------


## The party's value on an axis: the average over `party_size` babies (at least the
## number who acted).
func axis(id: StringName, party_size: int = 0) -> int:
	return int(_averaged("axes", party_size).get(id, 0))


func actor_axis(actor: StringName, id: StringName) -> int:
	if not actors_data.has(actor):
		return 0
	return int((actors_data[actor]["axes"] as Dictionary).get(id, 0))


func actors() -> Array[StringName]:
	return HllEndingCatalogue.sorted_ids(actors_data)


## The party's view for endings and party beats: averaged axes and tags, and the facts
## (already checked, StringName keys). The party size is the "babies" fact when given.
func party_scope(facts: Dictionary) -> HllEndingRules.Scope:
	var size := int(facts.get(&"babies", 0))
	var scope := HllEndingRules.Scope.new()
	scope.axes = _averaged("axes", size)
	scope.tags = _averaged("tags", size)
	scope.facts = facts.duplicate()
	return scope


## One actor's own view for baby beats. An actor who did nothing has all zeros.
func actor_scope(actor: StringName, facts: Dictionary) -> HllEndingRules.Scope:
	var scope := HllEndingRules.Scope.new()
	if actors_data.has(actor):
		scope.axes = (actors_data[actor]["axes"] as Dictionary).duplicate()
		scope.tags = (actors_data[actor]["tags"] as Dictionary).duplicate()
	scope.facts = facts.duplicate()
	return scope


func _averaged(part: String, party_size: int) -> Dictionary:
	var totals: Dictionary = {}
	for actor: StringName in actors_data:
		var table: Dictionary = actors_data[actor][part]
		for key: Variant in table:
			var id := StringName(str(key))
			totals[id] = int(totals.get(id, 0)) + int(table[key])
	var size := maxi(maxi(party_size, actors_data.size()), 1)
	var out: Dictionary = {}
	for id: StringName in totals:
		out[id] = roundi(float(totals[id]) / float(size))
	return out


## The action `actor` did most, ties to the lower id; &"" when none. With `actor` empty,
## the whole party's.
func top_action(actor: StringName = &"") -> StringName:
	var totals: Dictionary = {}
	for who: StringName in actors_data:
		if actor != &"" and who != actor:
			continue
		var done: Dictionary = actors_data[who]["done"]
		for key: Variant in done:
			var id := StringName(str(key))
			totals[id] = int(totals.get(id, 0)) + int(done[key])
	var best: StringName = &""
	for id in HllEndingCatalogue.sorted_ids(totals):
		if best == &"" or int(totals[id]) > int(totals[best]):
			best = id
	return best


## The axis furthest from zero for `actor`: {"axis": id, "value": int}. Ties go to the
## lower id; an actor with no axes gives the first catalogue axis at 0.
func top_axis(actor: StringName) -> Dictionary:
	var ids := catalogue.axis_ids()
	var best: Dictionary = {"axis": ids[0] if not ids.is_empty() else &"", "value": 0}
	for id in ids:
		var value := actor_axis(actor, id)
		if absi(value) > absi(int(best["value"])):
			best = {"axis": id, "value": value}
	return best


# --- saved form -------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"day": day,
		"actors": _actors_dict(),
		"today": today.duplicate(),
		"keys": keys.duplicate(),
		"recorded": recorded,
		"final": final.duplicate(true),
	}


static func default_dict() -> Dictionary:
	return HllReputation.new(HllEndingCatalogue.new()).to_dict()


## Replaces the state with saved data. Nothing changes and the problem is returned when
## the data does not fit the schema.
func restore(data: Variant) -> String:
	if not data is Dictionary:
		return "reputation must be an object"
	var plain: Variant = HllSaveCodec.plain_data(data)
	var problem := HllSchema.validate(plain, schema())
	if not problem.is_empty():
		return problem
	var saved: Dictionary = plain
	var closing: Dictionary = saved["final"]
	if not closing.is_empty() and closing.size() != 3:
		return "final must be empty or hold ending, generation and lines"
	for actor: Variant in saved["actors"]:
		if not HllEndingRules.is_id(str(actor)):
			return "actor '%s' is not a valid id" % actor
	day = int(saved["day"])
	actors_data.clear()
	for actor: Variant in saved["actors"]:
		var entry: Dictionary = saved["actors"][actor]
		actors_data[StringName(str(actor))] = {
			"axes": _int_values(entry["axes"]),
			"tags": _int_values(entry["tags"]),
			"done": _int_values(entry["done"]),
		}
	today.clear()
	for slot: Variant in saved["today"]:
		today[str(slot)] = int(saved["today"][slot])
	keys.clear()
	for key: Variant in saved["keys"]:
		keys.append(str(key))
	recorded = int(saved["recorded"])
	final = _final_from(closing)
	return ""


static func from_dict(data: Variant, p_catalogue: HllEndingCatalogue = null) -> HllReputation:
	var out := HllReputation.new(p_catalogue)
	if not out.restore(data).is_empty():
		return HllReputation.new(p_catalogue)
	return out


static func schema() -> Dictionary:
	var axis_table := _table_spec(-HllEndingRules.AXIS_LIMIT, HllEndingRules.AXIS_LIMIT, 64)
	var count_table := _table_spec(0, HllEndingRules.COUNT_LIMIT, 256)
	return {
		"type": "dict",
		"strict": true,
		"required": ["version", "day", "actors", "today", "keys", "recorded", "final"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": VERSION},
			"day": {"type": "int", "min": 0, "max": MAX_DAY},
			"actors":
			{
				"type": "dict",
				"max": MAX_ACTORS,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["axes", "tags", "done"],
					"fields": {"axes": axis_table, "tags": count_table, "done": count_table},
				},
			},
			"today": {"type": "dict", "max": 4096, "key_max": 130, "values": _count_spec()},
			"keys":
			{
				"type": "array",
				"max": MAX_KEYS,
				"items": {"type": "string", "pattern": KEY_PATTERN},
			},
			"recorded": _count_spec(),
			"final": _final_spec(),
		},
	}


static func _final_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"fields":
		{
			"ending": {"type": "string", "pattern": HllEndingRules.ID_PATTERN},
			"generation": {"type": "int", "min": 1, "max": 10000},
			"lines":
			{
				"type": "array",
				"max": MAX_FINAL_LINES,
				"items": {"type": "string", "max": MAX_LINE},
			},
		},
	}


static func _table_spec(low: int, high: int, count: int) -> Dictionary:
	return {
		"type": "dict",
		"max": count,
		"key_max": 64,
		"values": {"type": "int", "min": low, "max": high},
	}


static func _count_spec() -> Dictionary:
	return {"type": "int", "min": 0, "max": HllEndingRules.COUNT_LIMIT}


static func _final_from(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	var lines: Array[String] = []
	for line: Variant in raw["lines"]:
		lines.append(str(line))
	return {"ending": str(raw["ending"]), "generation": int(raw["generation"]), "lines": lines}


func _actors_dict() -> Dictionary:
	var out: Dictionary = {}
	for actor: StringName in actors_data:
		var entry: Dictionary = actors_data[actor]
		out[String(actor)] = {
			"axes": _text_keys(entry["axes"]),
			"tags": _text_keys(entry["tags"]),
			"done": _text_keys(entry["done"]),
		}
	return out


static func _text_keys(table: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in table:
		out[str(key)] = int(table[key])
	return out


static func _int_values(table: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in table:
		out[StringName(str(key))] = int(table[key])
	return out
