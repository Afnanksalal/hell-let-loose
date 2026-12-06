class_name HllWorld
extends RefCounted
## The progressive world (D190): the discovery tree, the day generator and the world's
## memory behind one host-owned object, saved as the campaign section `world`.
##
## Everything here is host-authoritative. The host reports what the party did with
## `record`, starts each day with `begin_day` (asked twice for the same day, it gives the
## same plan) and answers client requests through `handle`, which checks every field.
## Other systems gate content with `unlocks.is_unlocked(id)`.
##
## Integration: the integrator stores `to_dict()` under the campaign key `world`, checks
## it with `schema()`, and builds the world on load with `from_dict`. A section that is
## missing or damaged gives a fresh world and `load_error` says why, so the campaign
## still opens. `default_section()` is what a new campaign starts with.

const SECTION: StringName = &"world"
const VERSION: int = 1
const MAX_PLAN_KEYS: int = 4096
const KEY_MASK: int = 0x1FFFFFFF
const SEED_MASK: int = 0x7FFFFFFF
const REPAIR_UNLOCK: StringName = &"verb_fix_things"
const ID_OR_EMPTY: String = "^([a-z][a-z0-9_]{0,63})?$"
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

const REQUEST_SCHEMA: Dictionary = {
	"type": "dict",
	"strict": true,
	"required": ["op"],
	"fields":
	{
		"op": {"type": "string", "min": 1, "max": 24},
		"mark": {"type": "int", "min": 0, "max": HllHouseMemory.MAX_MARKS - 1},
		"id": {"type": "string", "min": 1, "max": 64, "pattern": ID_PATTERN},
	},
}

var registry: HllRegistry
var unlocks: HllUnlocks = HllUnlocks.new()
var tree: HllDiscoveryTree
var memory: HllWorldMemory = HllWorldMemory.new()
var novelty: HllNoveltyPort = HllNoveltyPort.new()
var generator: HllDayGenerator
var world_seed: int = 0
## The last day the world was told about.
var day: int = 0
## Today's plan, or empty before the first day.
var plan: Dictionary = {}
## Why the last `from_dict` fell back to a fresh world, or "".
var load_error: String = ""

var _seen: Dictionary = {}
var _seen_order: Array[int] = []
var _id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)


func _init(p_registry: HllRegistry, p_seed: int = 0) -> void:
	registry = p_registry
	world_seed = p_seed & SEED_MASK
	tree = HllDiscoveryTree.from_registry(registry, unlocks)
	generator = HllDayGenerator.new(registry)
	tree.grant_starting(0)


## A world read from a saved section. Never fails: damaged data gives a fresh world
## whose `load_error` names the problem.
static func from_dict(p_registry: HllRegistry, data: Variant) -> HllWorld:
	var p_seed: int = 0
	if data is Dictionary and (data as Dictionary).get("seed") is int:
		p_seed = int((data as Dictionary)["seed"])
	var world := HllWorld.new(p_registry, p_seed)
	world.load_error = world.load_dict(data)
	return world


# --- the day ------------------------------------------------------------------------


## Starts day `new_day`. The same day asked twice returns the plan already made. A day
## before the current plan is refused, so a late duplicate cannot rewind the world.
func begin_day(new_day: int) -> HllDayGenerator.Result:
	var out := HllDayGenerator.Result.new()
	if new_day < 0 or new_day > HllSaveCodec.MAX_DAY:
		out.error = "day %d is out of range" % new_day
		return out
	if not plan.is_empty() and new_day == int(plan["day"]):
		out.plan = plan.duplicate(true)
		return out
	if not plan.is_empty() and new_day < int(plan["day"]):
		out.error = "day %d is already past" % new_day
		return out
	var made := generator.generate(world_seed, new_day, unlocks, memory, novelty, _seen)
	if not made.ok():
		return made
	var problem := _commit_neighbour(made.plan, new_day)
	if not problem.is_empty():
		out.error = problem
		return out
	for pair in HllDayGenerator.marks_of(made.plan):
		novelty.mark(pair[0], pair[1])
	_remember_key(int(made.plan["key"]))
	day = new_day
	unlocks.day = new_day
	plan = made.plan
	out.plan = plan.duplicate(true)
	return out


## Counts something the party did and opens what it unlocks.
func record(event: StringName, amount: int = 1) -> HllDiscoveryTree.Outcome:
	return tree.record(event, amount, day)


## The neighbour remembers a deed the party did (a `deed` part). Returns "" or the problem.
func remember_deed(neighbour_id: StringName, deed: StringName) -> String:
	var part := registry.get_resource(HllWorldContent.KIND_DAY_PART, deed) as HllDayPart
	if part == null or part.slot != &"deed":
		return "unknown deed '%s'" % deed
	return memory.remember(neighbour_id, deed, part.memory_weight, day)


## The house takes a mark. The mark's room has to be open. Returns "" or the problem.
func leave_mark(part_id: StringName, cause: String) -> String:
	var part := registry.get_resource(HllWorldContent.KIND_DAY_PART, part_id) as HllDayPart
	if part == null or part.slot != &"house_mark":
		return "unknown house mark '%s'" % part_id
	if not unlocks.is_unlocked(StringName("room_%s" % part.room)):
		return "the %s is not open yet" % part.room
	return memory.house.add_mark(part_id, part.room, cause, day)


## Repairs mark `index`. Needs the verb to fix things and a mark that can be repaired.
func repair_mark(index: int) -> String:
	if not unlocks.is_unlocked(REPAIR_UNLOCK):
		return "the party has not learned to fix things"
	if index < 0 or index >= memory.house.marks.size():
		return "there is no mark %d" % index
	var part := (
		registry.get_resource(HllWorldContent.KIND_DAY_PART, memory.house.marks[index]["part"])
		as HllDayPart
	)
	if part != null and not part.repairable:
		return "this mark cannot be repaired"
	var styles := generator.parts_in(&"house_repair")
	if styles.is_empty():
		return "nobody knows how to repair this"
	var pick := hash("%d/repair/%d/%d" % [world_seed, index, day]) % styles.size()
	return memory.house.repair(index, styles[pick].id, day)


## An heirloom (an `heirloom` part) is handed down.
func hand_down(heirloom: StringName, cause: String) -> String:
	var part := registry.get_resource(HllWorldContent.KIND_DAY_PART, heirloom) as HllDayPart
	if part == null or part.slot != &"heirloom":
		return "unknown heirloom '%s'" % heirloom
	return memory.house.add_heirloom(heirloom, cause, day)


## Ends the generation. Today's plan is dropped so the next day is built fresh.
func end_generation() -> String:
	var problem := memory.advance_generation()
	if problem.is_empty():
		plan = {}
	return problem


# --- client requests ----------------------------------------------------------------


## Answers a request from a client: {"op": "repair_mark", "mark": n} or {"op": "progress",
## "id": unlock id}. Returns {"ok": bool, "error": String, ...}. A refused request
## changes nothing.
func handle(payload: Variant) -> Dictionary:
	var problem := HllSchema.validate(payload, REQUEST_SCHEMA, "$.request")
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	var request: Dictionary = payload
	match String(request["op"]):
		"repair_mark":
			if not request.has("mark"):
				return {"ok": false, "error": "$.request.mark: is required"}
			var failure := repair_mark(int(request["mark"]))
			return {"ok": failure.is_empty(), "error": failure}
		"progress":
			if not request.has("id"):
				return {"ok": false, "error": "$.request.id: is required"}
			var info := tree.progress(StringName(request["id"]))
			return {"ok": bool(info["known"]), "error": "", "progress": info}
	return {"ok": false, "error": "unknown request '%s'" % request["op"]}


# --- saving -------------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"seed": world_seed,
		"day": day,
		"unlocks": unlocks.to_dict(),
		"counters": tree.to_dict(),
		"memory": memory.to_dict(),
		"novelty": novelty.to_dict(),
		"plan": plan.duplicate(true),
		"plan_keys": _seen_order.duplicate(),
	}


## A new campaign's section: what `to_dict` gives for a world with no history.
static func default_section() -> Dictionary:
	return {
		"version": VERSION,
		"seed": 0,
		"day": 0,
		"unlocks": HllUnlocks.default_dict(),
		"counters": {},
		"memory": HllWorldMemory.default_dict(),
		"novelty": {},
		"plan": {},
		"plan_keys": [],
	}


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required":
		["version", "seed", "day", "unlocks", "counters", "memory", "novelty", "plan", "plan_keys"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": VERSION},
			"seed": {"type": "int", "min": 0, "max": SEED_MASK},
			"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"unlocks": HllUnlocks.schema(),
			"counters": HllDiscoveryTree.schema(),
			"memory": HllWorldMemory.schema(),
			"novelty": HllNoveltyPort.schema(),
			"plan": _plan_schema(),
			# Optional, kept by the game (HllWorldFront), not by the world: see HllVisitor (D260).
			"visitor": HllVisitor.schema(),
			"plan_keys":
			{
				"type": "array",
				"max": MAX_PLAN_KEYS,
				"items": {"type": "int", "min": 0, "max": KEY_MASK}
			},
		},
	}


## Replaces the world's state with `data`. Returns "" or the problem; on a problem the
## state is left as it was. Content that changed since the save is handled: new starting
## unlocks open, counters for events no rule counts any more are dropped.
func load_dict(data: Variant) -> String:
	var problem := HllSchema.validate(data, schema(), "$.world")
	if not problem.is_empty():
		return problem
	var source: Dictionary = data
	problem = unlocks.validate_dict(source["unlocks"])
	if problem.is_empty():
		problem = memory.validate_dict(source["memory"])
	if problem.is_empty():
		problem = _plan_problem(source["plan"])
	if not problem.is_empty():
		return problem
	world_seed = int(source["seed"])
	day = int(source["day"])
	unlocks.load_dict(source["unlocks"])
	tree.load_dict(source["counters"])
	memory.load_dict(source["memory"])
	novelty.load_dict(source["novelty"])
	plan = (source["plan"] as Dictionary).duplicate(true)
	_seen = {}
	_seen_order = []
	for key: Variant in source["plan_keys"]:
		_remember_key(int(key))
	tree.grant_starting(day)
	tree.refresh(day)
	return ""


# --- internals ----------------------------------------------------------------------


## Adds a new neighbour to the street and records the visit. The only step of
## starting a day that can fail, so it runs before anything else changes.
func _commit_neighbour(made: Dictionary, new_day: int) -> String:
	var neighbour: Dictionary = made["neighbour"]
	if neighbour.is_empty():
		return ""
	var id := StringName(String(neighbour["id"]))
	if bool(neighbour["is_new"]):
		var problem := memory.add_neighbour(
			id, String(neighbour["name"]), StringName(String(neighbour["trait"])), new_day
		)
		if not problem.is_empty():
			return problem
	return memory.record_visit(id, new_day)


func _remember_key(key: int) -> void:
	if _seen.has(key):
		return
	_seen[key] = true
	_seen_order.append(key)
	if _seen_order.size() > MAX_PLAN_KEYS:
		_seen.erase(_seen_order.pop_front())


static func _plan_schema() -> Dictionary:
	var id_text := {"type": "string", "min": 1, "max": 64, "pattern": ID_PATTERN}
	var id_or_empty := {"type": "string", "max": 64, "pattern": ID_OR_EMPTY}
	var id_list := {"type": "array", "max": 4, "items": id_text}
	return {
		"type": "dict",
		"strict": true,
		"fields":
		{
			"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"key": {"type": "int", "min": 0, "max": KEY_MASK},
			"weather": id_text,
			"parent_mood": id_text,
			"schedule": id_text,
			"visitors": id_list,
			"house_changes": id_list,
			"special_event": id_or_empty,
			"holiday": id_or_empty,
			"modifiers": id_list,
			"incident":
			{
				"type": "dict",
				"strict": true,
				"required": ["who", "deed", "fallout"],
				"fields": {"who": id_text, "deed": id_text, "fallout": id_text},
			},
			"neighbour":
			{
				"type": "dict",
				"strict": true,
				"fields":
				{
					"id": id_text,
					"name": {"type": "string", "min": 1, "max": HllWorldMemory.MAX_NAME},
					"trait": id_text,
					"is_new": {"type": "bool"},
					"opinion":
					{
						"type": "int",
						"min": -HllWorldMemory.MAX_OPINION,
						"max": HllWorldMemory.MAX_OPINION
					},
					"recall":
					{
						"type": "dict",
						"strict": true,
						"fields":
						{
							"deed": id_text,
							"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
							"weight": {"type": "int", "min": -10, "max": 10},
							"generation":
							{"type": "int", "min": 1, "max": HllWorldMemory.MAX_GENERATION},
						},
					},
				},
			},
			"effects":
			{
				"type": "dict",
				"max": 64,
				"key_max": 64,
				"values": {"type": "number", "min": -100.0, "max": 100.0},
			},
		},
	}


## An empty plan is fine. A plan has to be whole.
static func _plan_problem(data: Dictionary) -> String:
	if data.is_empty():
		return ""
	for field in [
		"day",
		"key",
		"weather",
		"parent_mood",
		"schedule",
		"visitors",
		"house_changes",
		"special_event",
		"holiday",
		"incident",
		"modifiers",
		"neighbour",
		"effects"
	]:
		if not data.has(field):
			return "$.world.plan.%s: is required" % field
	if (data["visitors"] as Array).is_empty() or (data["modifiers"] as Array).is_empty():
		return "$.world.plan: a day has a visitor and a modifier"
	var neighbour: Dictionary = data["neighbour"]
	if not neighbour.is_empty():
		for field in ["id", "name", "trait", "is_new", "opinion", "recall"]:
			if not neighbour.has(field):
				return "$.world.plan.neighbour.%s: is required" % field
		var recall: Dictionary = neighbour["recall"]
		if not recall.is_empty() and recall.size() != 4:
			return "$.world.plan.neighbour.recall: incomplete"
	return ""
