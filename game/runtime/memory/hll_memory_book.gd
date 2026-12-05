class_name HllMemoryBook
extends RefCounted
## Memories captured from real events, and the record of why each exists (D082, D083).
##
## Strength lives where it always did, in the two HllMemory tables (`memory` and `habits`).
## The book adds the chronicle: for each memory, the kind of event that made it, the day,
## the generation and the keepsake that can bring it back. `ingest` turns a host-observed
## event (a story choice, a household verb, a battle move, a won fight, a friendship) into a
## memory by the rules in HllMemoryRules, and the same event id is only ever counted once.
##
## Forgetting is narrative only. It changes the strength of a memory and nothing else: the
## chronicle record stays (so the finale can refer to what happened), and no collection,
## cosmetic, upgrade, item or save is read or written here. The book does not hold a
## reference to any of them. A forgotten memory is brought back only by `recover`, which
## needs its keepsake, respects a cooldown and a limit, and is idempotent per event id.
##
## Call `end_day` after HllMemory.end_day on both tables.

const SAVE_VERSION: int = 1
const MAX_RECORDS: int = 512
const MAX_PROCESSED: int = 512
## An event id older than this many days is dropped from the duplicate check.
const PROCESSED_DAYS: int = 7
const EVENT_ID_PATTERN: String = "^[a-z0-9][a-z0-9_]{0,95}$"
const MAX_FIELD_LENGTH: int = 64

var rules: HllMemoryRules
var memory: HllMemory
var habits: HllMemory
var generation: int = 1
## id -> {kind, table, source, day, generation, anchor, event_id, recoveries, last_recovery_day}
var records: Dictionary = {}

var _processed: Dictionary = {}


## What `ingest` or `recover` did.
class Outcome:
	extends RefCounted
	enum Status { CAPTURED, REINFORCED, RECOVERED, DUPLICATE, IGNORED, INVALID, FORGOTTEN, REFUSED }
	var status: Status = Status.IGNORED
	var id: StringName = &""
	var reason: String = ""

	func ok() -> bool:
		return (
			status == Status.CAPTURED or status == Status.REINFORCED or status == Status.RECOVERED
		)


func _init(
	p_rules: HllMemoryRules, p_memory: HllMemory, p_habits: HllMemory, p_generation: int = 1
) -> void:
	rules = p_rules
	memory = p_memory
	habits = p_habits
	generation = p_generation


## Counts one real event. `event` is {"type", "event_id", ...fields}; the fields a rule's id
## template names must be present. Unknown types, malformed ids and over-long fields are
## INVALID and change nothing.
func ingest(event: Dictionary, state: CampaignState) -> Outcome:
	var refusal := _event_refusal(event)
	if refusal != null:
		return refusal
	var rule := rules.capture_for(event)
	if rule.is_empty():
		return _out(Outcome.Status.IGNORED, &"", "no rule makes a memory from this event")
	var id := rules.memory_id_for(rule, event)
	if id == &"":
		return _out(Outcome.Status.INVALID, &"", "the event does not fill the memory id")
	var table := _table(rule["table"])
	if not _can_hold(id, table):
		return _out(Outcome.Status.REFUSED, id, "the chronicle is full")
	_remember_event(event["event_id"], state.day_index)
	if table.has_memory(id):
		return _touch(id, table, state)
	var kind: StringName = rule["kind"]
	table.entry_configs[id] = rules.config_for(kind, table.config)
	table.learn(id, state, rules.start_of(kind))
	records[id] = {
		"kind": String(kind),
		"table": String(rule["table"]),
		"source": String(rule["event"]),
		"day": state.day_index,
		"generation": generation,
		"anchor": String(rule["anchor"]),
		"event_id": event["event_id"],
		"recoveries": 0,
		"last_recovery_day": -1,
	}
	return _out(Outcome.Status.CAPTURED, id, "")


## Brings a faded or forgotten memory back to the recovery strength, once per event id.
## `held` lists the keepsake kinds the caller found in the party's item ledger; the memory's
## keepsake must be among them. Refused while the memory is still strong, inside the
## cooldown or past the limit; a refusal changes nothing.
func recover(
	id: StringName, held: Array[StringName], event_id: String, state: CampaignState
) -> Outcome:
	var refusal := _recovery_input_refusal(id, event_id)
	if refusal == null:
		refusal = _recovery_state_refusal(id, held, state)
	if refusal != null:
		return refusal
	var record: Dictionary = records[id]
	_remember_event(event_id, state.day_index)
	_table(StringName(record["table"] as String)).restore(id, rules.recovery_to, state)
	record["recoveries"] = int(record["recoveries"]) + 1
	record["last_recovery_day"] = state.day_index
	return _out(Outcome.Status.RECOVERED, id, "")


## Strength of a memory in whichever table holds it; 0 when unknown.
func strength_of(id: StringName) -> float:
	if not records.has(id):
		return 0.0
	return _table(StringName((records[id] as Dictionary)["table"] as String)).strength_of(id)


## Every chronicle record with whether it is still remembered, sorted by id. The finale can
## refer to any of these as something that happened; only `cited` ones may be told as
## something the character still recalls (strength at or above the data's threshold).
func finale_references() -> Array[Dictionary]:
	var ids: Array = records.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	var out: Array[Dictionary] = []
	for id: StringName in ids:
		var record: Dictionary = (records[id] as Dictionary).duplicate()
		var strength := strength_of(id)
		record["id"] = String(id)
		record["strength"] = strength
		record["remembered"] = strength > 0.0
		record["cited"] = strength >= rules.cite_strength
		out.append(record)
	return out


## Drops duplicate-check ids that are too old to be retried.
func end_day(state: CampaignState) -> void:
	for event_id: String in _processed.keys():
		if state.day_index - int(_processed[event_id]) > PROCESSED_DAYS:
			_processed.erase(event_id)


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": generation,
		"records": records.duplicate(true),
		"processed": _processed.duplicate(),
	}


## Rebuilds the book around loaded tables and re-attaches each memory's kind tuning.
static func from_dict(
	raw: Dictionary, p_rules: HllMemoryRules, p_memory: HllMemory, p_habits: HllMemory
) -> HllMemoryBook:
	var book := HllMemoryBook.new(p_rules, p_memory, p_habits, int(raw["generation"]))
	for key: Variant in raw["records"]:
		var record: Dictionary = (raw["records"][key] as Dictionary).duplicate(true)
		var id := StringName(key)
		book.records[id] = record
		var table := book._table(StringName(record["table"] as String))
		var kind := StringName(record["kind"] as String)
		if p_rules.has_kind(kind):
			table.entry_configs[id] = p_rules.config_for(kind, table.config)
	for event_id: Variant in raw["processed"]:
		book._processed[String(event_id)] = int(raw["processed"][event_id])
	return book


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllMemoryRules.ID_PATTERN}
	var record := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"kind",
			"table",
			"source",
			"day",
			"generation",
			"anchor",
			"event_id",
			"recoveries",
			"last_recovery_day"
		],
		"fields":
		{
			"kind": id_text,
			"table": {"type": "string", "pattern": "^(memory|habits)$"},
			"source": id_text,
			"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"anchor": {"type": "string", "max": 64},
			"event_id": {"type": "string", "max": 96},
			"recoveries": {"type": "int", "min": 0, "max": 100},
			"last_recovery_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["generation", "records", "processed"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"records": {"type": "dict", "max": MAX_RECORDS, "key_max": 64, "values": record},
			"processed":
			{
				"type": "dict",
				"max": MAX_PROCESSED,
				"key_max": 96,
				"values": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			},
		},
	}


static func empty_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "generation": 1, "records": {}, "processed": {}}


func _event_refusal(event: Dictionary) -> Outcome:
	var problem := _event_problem(event)
	if not problem.is_empty():
		return _out(Outcome.Status.INVALID, &"", problem)
	if _processed.has(event["event_id"]):
		return _out(Outcome.Status.DUPLICATE, &"", "event already counted")
	return null


## An event for a memory the book already holds: it reinforces it, unless it is forgotten.
func _touch(id: StringName, table: HllMemory, state: CampaignState) -> Outcome:
	if table.use(id, state):
		return _out(Outcome.Status.REINFORCED, id, "")
	return _out(Outcome.Status.FORGOTTEN, id, "forgotten; a keepsake may bring it back")


func _recovery_input_refusal(id: StringName, event_id: String) -> Outcome:
	if RegEx.create_from_string(EVENT_ID_PATTERN).search(event_id) == null:
		return _out(Outcome.Status.INVALID, id, "bad event id")
	if _processed.has(event_id):
		return _out(Outcome.Status.DUPLICATE, id, "event already counted")
	if not records.has(id):
		return _out(Outcome.Status.INVALID, id, "no such memory")
	return null


func _recovery_state_refusal(
	id: StringName, held: Array[StringName], state: CampaignState
) -> Outcome:
	var record: Dictionary = records[id]
	var anchor := StringName(record["anchor"] as String)
	if anchor == &"" or not held.has(anchor):
		return _out(Outcome.Status.REFUSED, id, "needs its keepsake")
	if _table(StringName(record["table"] as String)).strength_of(id) >= rules.recovery_to:
		return _out(Outcome.Status.REFUSED, id, "still remembered")
	if int(record["recoveries"]) >= rules.max_recoveries:
		return _out(Outcome.Status.REFUSED, id, "cannot be recovered again")
	var last := int(record["last_recovery_day"])
	if last >= 0 and state.day_index - last < rules.cooldown_days:
		return _out(Outcome.Status.REFUSED, id, "too soon after the last recovery")
	return null


func _table(name: StringName) -> HllMemory:
	return habits if name == HllMemoryRules.TABLE_HABITS else memory


func _can_hold(id: StringName, table: HllMemory) -> bool:
	if table.has_memory(id):
		return true
	return records.size() < MAX_RECORDS and _processed.size() < MAX_PROCESSED


func _remember_event(event_id: String, day: int) -> void:
	_processed[event_id] = day


func _event_problem(event: Dictionary) -> String:
	var type: Variant = event.get("type")
	if not type is String or not HllMemoryRules.EVENT_TYPES.has(StringName(type as String)):
		return "unknown event type"
	var event_id: Variant = event.get("event_id")
	if (
		not event_id is String
		or RegEx.create_from_string(EVENT_ID_PATTERN).search(event_id as String) == null
	):
		return "bad event id"
	if event.size() > 12:
		return "too many fields"
	for key: Variant in event:
		var value: Variant = event[key]
		if not key is String or not (value is String or value is int or value is bool):
			return "fields must be text, whole numbers or flags"
		if str(value).length() > MAX_FIELD_LENGTH:
			return "a field is too long"
	return ""


static func _out(status: Outcome.Status, id: StringName, reason: String) -> Outcome:
	var out := Outcome.new()
	out.status = status
	out.id = id
	out.reason = reason
	return out
