# gdlint: disable=max-public-methods
# One saved object: every public method is an operation the host validates, and the
# neighbours and the house share one schema and one generation counter.
class_name HllWorldMemory
extends RefCounted
## What the world remembers (D193). Neighbours keep a short list of what the party did to
## or for them and feel about the party accordingly. The house keeps its marks, scars
## and heirlooms. When a generation ends, opinions cool and neighbours who have been
## around for a while stop visiting, but their memories and the house stay.
##
## Plain state with caps, no content lookups: HllWorld checks ids against the
## registry and the unlocks before calling in. Every method refuses bad input with a
## message and leaves the state as it was.

const MAX_NEIGHBOURS: int = 48
const MAX_MEMORIES: int = 12
const MAX_MARKS: int = 64
const MAX_HEIRLOOMS: int = 64
const MAX_GENERATION: int = 99
const MAX_OPINION: int = 100
const OPINION_PER_WEIGHT: int = 3
## A neighbour stops visiting after this many generations.
const RETIRE_AFTER: int = 3
const MAX_NAME: int = 64
const MAX_CAUSE: int = 200
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const NEIGHBOUR_PREFIX: String = "neighbour_"

var generation: int = 1
var next_neighbour: int = 1
## neighbour id -> {name, trait, opinion, visits, last_visit, age, memories}
var neighbours: Dictionary = {}
## {part, room, day, generation, cause, repaired, repair_style, repaired_day}
var marks: Array[Dictionary] = []
## {id, cause, day, generation}
var heirlooms: Array[Dictionary] = []

var _id_pattern: RegEx = RegEx.create_from_string(ID_PATTERN)

# --- neighbours ---------------------------------------------------------------------


## The id the next neighbour will get.
func preview_neighbour_id() -> StringName:
	return StringName("%s%d" % [NEIGHBOUR_PREFIX, next_neighbour])


func can_add_neighbour() -> bool:
	return neighbours.size() < MAX_NEIGHBOURS


func has_neighbour(id: StringName) -> bool:
	return neighbours.has(id)


func neighbour(id: StringName) -> Dictionary:
	return (neighbours.get(id, {}) as Dictionary).duplicate(true)


func is_active(id: StringName) -> bool:
	return neighbours.has(id) and int(neighbours[id]["age"]) < RETIRE_AFTER


## Neighbours who still visit, sorted by id.
func active_ids() -> Array[StringName]:
	return _ids_where(true)


## Neighbours who have moved on but are remembered, sorted by id.
func retired_ids() -> Array[StringName]:
	return _ids_where(false)


func name_taken(full_name: String) -> bool:
	for id: StringName in neighbours:
		if String(neighbours[id]["name"]) == full_name:
			return true
	return false


## Adds the neighbour `preview_neighbour_id()` named. Returns "" or the problem.
func add_neighbour(id: StringName, full_name: String, trait_id: StringName, day: int) -> String:
	var problem := _neighbour_problem(id, full_name, trait_id, day)
	if not problem.is_empty():
		return problem
	neighbours[id] = {
		"name": full_name,
		"trait": trait_id,
		"opinion": 0,
		"visits": 0,
		"last_visit": day,
		"age": 0,
		"memories": [],
	}
	next_neighbour += 1
	return ""


func record_visit(id: StringName, day: int) -> String:
	if not neighbours.has(id):
		return "unknown neighbour '%s'" % id
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	var entry: Dictionary = neighbours[id]
	entry["visits"] = mini(int(entry["visits"]) + 1, 1000000)
	entry["last_visit"] = day
	return ""


## The neighbour remembers a deed. `weight` is -10 (a grudge) to 10 (fond). The opinion
## moves with it. At the memory cap the weakest memory is forgotten.
func remember(id: StringName, deed: StringName, weight: int, day: int) -> String:
	if not neighbours.has(id):
		return "unknown neighbour '%s'" % id
	if _id_pattern.search(String(deed)) == null:
		return "deed '%s' is not lower snake case" % deed
	if weight < -10 or weight > 10:
		return "memory weight must be between -10 and 10"
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	var entry: Dictionary = neighbours[id]
	var memories: Array = entry["memories"]
	memories.append({"deed": deed, "day": day, "weight": weight, "generation": generation})
	if memories.size() > MAX_MEMORIES:
		memories.remove_at(_weakest(memories))
	entry["opinion"] = clampi(
		int(entry["opinion"]) + weight * OPINION_PER_WEIGHT, -MAX_OPINION, MAX_OPINION
	)
	return ""


## The memory that matters most to the neighbour: the largest weight by size, the most
## recent among equals. Empty when there is none.
func strongest_memory(id: StringName) -> Dictionary:
	if not neighbours.has(id):
		return {}
	var best: Dictionary = {}
	for memory: Dictionary in neighbours[id]["memories"]:
		if best.is_empty() or _stronger(memory, best):
			best = memory
	return best.duplicate()


# --- the house ----------------------------------------------------------------------


## Leaves a mark in `room`. Returns "" (the mark is `marks.size() - 1`) or the problem.
func add_mark(part: StringName, room: StringName, cause: String, day: int) -> String:
	if _id_pattern.search(String(part)) == null or _id_pattern.search(String(room)) == null:
		return "a mark needs a part id and a room id"
	if cause.strip_edges().is_empty() or cause.length() > MAX_CAUSE:
		return "a mark needs a cause of up to %d characters" % MAX_CAUSE
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	if marks.size() >= MAX_MARKS:
		return "the house cannot take more than %d marks" % MAX_MARKS
	(
		marks
		. append(
			{
				"part": part,
				"room": room,
				"day": day,
				"generation": generation,
				"cause": cause,
				"repaired": false,
				"repair_style": "",
				"repaired_day": -1,
			}
		)
	)
	return ""


## Repairs mark number `index`. The mark stays as a scar that remembers the repair.
func repair(index: int, style: StringName, day: int) -> String:
	if index < 0 or index >= marks.size():
		return "there is no mark %d" % index
	if bool(marks[index]["repaired"]):
		return "mark %d is already repaired" % index
	if _id_pattern.search(String(style)) == null:
		return "repair style '%s' is not lower snake case" % style
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	var entry: Dictionary = marks[index]
	entry["repaired"] = true
	entry["repair_style"] = style
	entry["repaired_day"] = day
	return ""


## Unrepaired marks in `room`: how worn it looks.
func wear(room: StringName) -> int:
	var total := 0
	for entry in marks:
		if entry["room"] == room and not bool(entry["repaired"]):
			total += 1
	return total


## Indexes of the marks in `room`, repaired ones included.
func mark_indexes(room: StringName) -> Array[int]:
	var out: Array[int] = []
	for i in marks.size():
		if marks[i]["room"] == room:
			out.append(i)
	return out


func has_heirloom(id: StringName) -> bool:
	for entry in heirlooms:
		if entry["id"] == id:
			return true
	return false


## Passes `id` down. It is marked with the generation it came from.
func add_heirloom(id: StringName, cause: String, day: int) -> String:
	if _id_pattern.search(String(id)) == null:
		return "heirloom id '%s' is not lower snake case" % id
	if has_heirloom(id):
		return "'%s' is already an heirloom" % id
	if cause.strip_edges().is_empty() or cause.length() > MAX_CAUSE:
		return "an heirloom needs a cause of up to %d characters" % MAX_CAUSE
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return "day is out of range"
	if heirlooms.size() >= MAX_HEIRLOOMS:
		return "there is no room for more than %d heirlooms" % MAX_HEIRLOOMS
	heirlooms.append({"id": id, "cause": cause, "day": day, "generation": generation})
	return ""


# --- generations --------------------------------------------------------------------


## Ends a generation. Opinions cool by a quarter, memories lose half their weight but
## never vanish, neighbours age. Marks, scars and heirlooms are untouched.
func advance_generation() -> String:
	if generation >= MAX_GENERATION:
		return "the family tree stops at generation %d" % MAX_GENERATION
	generation += 1
	for id: StringName in neighbours:
		var entry: Dictionary = neighbours[id]
		entry["age"] = mini(int(entry["age"]) + 1, 1000)
		entry["opinion"] = int(float(entry["opinion"]) * 0.75)
		for memory: Dictionary in entry["memories"]:
			var weight := int(memory["weight"])
			var faded := maxi(1, int(ceil(absf(float(weight)) / 2.0)))
			memory["weight"] = signi(weight) * faded
	return ""


# --- saving -------------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {
		"generation": generation,
		"next_neighbour": next_neighbour,
		"neighbours": neighbours.duplicate(true),
		"marks": marks.duplicate(true),
		"heirlooms": heirlooms.duplicate(true),
	}


static func default_dict() -> Dictionary:
	return {
		"generation": 1,
		"next_neighbour": 1,
		"neighbours": {},
		"marks": [],
		"heirlooms": [],
	}


static func schema() -> Dictionary:
	var id_text := {"type": "string", "min": 1, "max": 64, "pattern": ID_PATTERN}
	var cause := {"type": "string", "min": 1, "max": MAX_CAUSE}
	var day := {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY}
	var gen := {"type": "int", "min": 1, "max": MAX_GENERATION}
	var memory := {
		"type": "dict",
		"strict": true,
		"required": ["deed", "day", "weight", "generation"],
		"fields":
		{
			"deed": id_text,
			"day": day,
			"weight": {"type": "int", "min": -10, "max": 10},
			"generation": gen,
		},
	}
	var neighbour_spec := {
		"type": "dict",
		"strict": true,
		"required": ["name", "trait", "opinion", "visits", "last_visit", "age", "memories"],
		"fields":
		{
			"name": {"type": "string", "min": 1, "max": MAX_NAME},
			"trait": id_text,
			"opinion": {"type": "int", "min": -MAX_OPINION, "max": MAX_OPINION},
			"visits": {"type": "int", "min": 0, "max": 1000000},
			"last_visit": day,
			"age": {"type": "int", "min": 0, "max": 1000},
			"memories": {"type": "array", "max": MAX_MEMORIES, "items": memory},
		},
	}
	var mark_spec := {
		"type": "dict",
		"strict": true,
		"required":
		["part", "room", "day", "generation", "cause", "repaired", "repair_style", "repaired_day"],
		"fields":
		{
			"part": id_text,
			"room": id_text,
			"day": day,
			"generation": gen,
			"cause": cause,
			"repaired": {"type": "bool"},
			"repair_style": {"type": "string", "max": 64, "pattern": "^([a-z][a-z0-9_]*)?$"},
			"repaired_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
		},
	}
	var heirloom_spec := {
		"type": "dict",
		"strict": true,
		"required": ["id", "cause", "day", "generation"],
		"fields": {"id": id_text, "cause": cause, "day": day, "generation": gen},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["generation", "next_neighbour", "neighbours", "marks", "heirlooms"],
		"fields":
		{
			"generation": gen,
			"next_neighbour": {"type": "int", "min": 1, "max": 1000000},
			"neighbours":
			{
				"type": "dict",
				"max": MAX_NEIGHBOURS,
				"key_max": 64,
				"values": neighbour_spec,
			},
			"marks": {"type": "array", "max": MAX_MARKS, "items": mark_spec},
			"heirlooms": {"type": "array", "max": MAX_HEIRLOOMS, "items": heirloom_spec},
		},
	}


## Why `data` cannot be loaded, or "". Checks the shape, the ids and the repair fields.
func validate_dict(data: Variant) -> String:
	var problem := HllSchema.validate(data, schema(), "$.memory")
	if not problem.is_empty():
		return problem
	var source: Dictionary = data
	var neighbours_in: Dictionary = source["neighbours"]
	for key: Variant in neighbours_in:
		var number := _neighbour_number(String(key))
		if number < 1 or number >= int(source["next_neighbour"]):
			return "$.memory.neighbours: '%s' is not a known neighbour id" % key
	if _has_duplicate_heirloom(source["heirlooms"]):
		return "$.memory.heirlooms: an heirloom is listed twice"
	for item: Dictionary in source["marks"]:
		var has_repair := not String(item["repair_style"]).is_empty()
		if bool(item["repaired"]) != has_repair or has_repair != (int(item["repaired_day"]) >= 0):
			return "$.memory.marks: repair fields do not match"
	return ""


## Replaces the state with `data`. Returns "" or the problem; on a problem nothing changes.
func load_dict(data: Variant) -> String:
	var problem := validate_dict(data)
	if not problem.is_empty():
		return problem
	var source: Dictionary = (data as Dictionary).duplicate(true)
	generation = int(source["generation"])
	next_neighbour = int(source["next_neighbour"])
	neighbours = {}
	var loaded: Dictionary = source["neighbours"]
	for key: Variant in loaded:
		var entry: Dictionary = loaded[key]
		entry["trait"] = StringName(entry["trait"])
		for memory: Dictionary in entry["memories"]:
			memory["deed"] = StringName(memory["deed"])
		neighbours[StringName(key)] = entry
	marks = []
	for item: Dictionary in source["marks"]:
		item["part"] = StringName(item["part"])
		item["room"] = StringName(item["room"])
		marks.append(item)
	heirlooms = []
	for item: Dictionary in source["heirlooms"]:
		item["id"] = StringName(item["id"])
		heirlooms.append(item)
	return ""


# --- internals ----------------------------------------------------------------------


func _neighbour_problem(
	id: StringName, full_name: String, trait_id: StringName, day: int
) -> String:
	var checks: Array[String] = [
		(
			"the street is full: no more than %d neighbours" % MAX_NEIGHBOURS
			if neighbours.size() >= MAX_NEIGHBOURS
			else ""
		),
		(
			"the next neighbour must be '%s'" % preview_neighbour_id()
			if id != preview_neighbour_id()
			else ""
		),
		(
			"a neighbour needs a name of up to %d characters" % MAX_NAME
			if full_name.strip_edges().is_empty() or full_name.length() > MAX_NAME
			else ""
		),
		"a neighbour called '%s' already lives here" % full_name if name_taken(full_name) else "",
		(
			"trait '%s' is not lower snake case" % trait_id
			if _id_pattern.search(String(trait_id)) == null
			else ""
		),
		"day is out of range" if day < 0 or day > HllSaveCodec.MAX_DAY else "",
	]
	for problem in checks:
		if not problem.is_empty():
			return problem
	return ""


func _ids_where(active: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in neighbours:
		if is_active(id) == active:
			out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func _neighbour_number(id: String) -> int:
	if not id.begins_with(NEIGHBOUR_PREFIX):
		return -1
	var tail := id.trim_prefix(NEIGHBOUR_PREFIX)
	return int(tail) if tail.is_valid_int() and str(int(tail)) == tail else -1


static func _has_duplicate_heirloom(list: Array) -> bool:
	var seen: Dictionary = {}
	for item: Dictionary in list:
		if seen.has(item["id"]):
			return true
		seen[item["id"]] = true
	return false


## Index of the memory to forget: smallest size, then oldest.
static func _weakest(memories: Array) -> int:
	var worst := 0
	for i in range(1, memories.size()):
		if _stronger(memories[worst], memories[i]):
			worst = i
	return worst


## True when `a` matters more than `b`.
static func _stronger(a: Dictionary, b: Dictionary) -> bool:
	var size_a := absi(int(a["weight"]))
	var size_b := absi(int(b["weight"]))
	if size_a != size_b:
		return size_a > size_b
	return int(a["day"]) > int(b["day"])
