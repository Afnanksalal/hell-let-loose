class_name HllStoryJournal
extends RefCounted
## What the party knows: its objectives, the clues found so far and the narration already
## told. It is saved with the campaign (see HllSaveCodec) and holds no authored text, only
## ids; `view` joins the ids to the authored titles for one character.
##
## Sharing: a SHARED clue belongs to the party and shows for every character, including
## one who joins later or missed the moment. A PERSONAL clue shows only for the character
## who found it. Only shared clues can gate the story (the engine mirrors them into the
## campaign as a `clue_<id>` flag); a personal clue never changes what the party is offered.
##
## Objectives: `active` -> `done` or `failed`. An interrupted session turns active
## objectives into `interrupted` and `resume` turns them back, so nothing is lost.

const VERSION: int = 1
const STATE_ACTIVE: String = "active"
const STATE_DONE: String = "done"
const STATE_FAILED: String = "failed"
const STATE_INTERRUPTED: String = "interrupted"
const MAX_OBJECTIVES: int = 64
const MAX_CLUES: int = 512
const MAX_NARRATED: int = 512
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
## The campaign flag a shared clue sets.
const CLUE_FLAG_PREFIX: String = "clue_"

## id -> {"state": String, "day": int}
var objectives: Dictionary = {}
## Each {"id": String, "day": int, "by": String, "scope": int}
var clues: Array[Dictionary] = []
var narrated: Array[String] = []
## The storylet waiting for a choice, {"storylet": String, "phase": int}, or empty.
var pending: Dictionary = {}


static func clue_flag(clue_id: StringName) -> StringName:
	return StringName(CLUE_FLAG_PREFIX + String(clue_id))


# --- objectives -------------------------------------------------------------------


## Opens an objective. Returns false when it is already open or closed.
func open_objective(id: StringName, day: int) -> bool:
	if objectives.has(String(id)) or objectives.size() >= MAX_OBJECTIVES:
		return false
	objectives[String(id)] = {"state": STATE_ACTIVE, "day": day}
	return true


func objective_state(id: StringName) -> String:
	if not objectives.has(String(id)):
		return ""
	return String((objectives[String(id)] as Dictionary)["state"])


## Closes an open objective as done. A closed objective stays as it ended.
func complete_objective(id: StringName) -> bool:
	return _close(id, STATE_DONE)


func fail_objective(id: StringName) -> bool:
	return _close(id, STATE_FAILED)


func _close(id: StringName, to_state: String) -> bool:
	var current := objective_state(id)
	if current != STATE_ACTIVE and current != STATE_INTERRUPTED:
		return false
	(objectives[String(id)] as Dictionary)["state"] = to_state
	return true


## Marks every active objective interrupted. Returns how many changed.
func interrupt_objectives() -> int:
	return _move_all(STATE_ACTIVE, STATE_INTERRUPTED)


## Puts interrupted objectives back to active. Returns how many changed.
func resume_objectives() -> int:
	return _move_all(STATE_INTERRUPTED, STATE_ACTIVE)


func _move_all(from_state: String, to_state: String) -> int:
	var moved := 0
	for id: String in objectives:
		var entry: Dictionary = objectives[id]
		if entry["state"] == from_state:
			entry["state"] = to_state
			moved += 1
	return moved


# --- clues ------------------------------------------------------------------------


## Records a discovery. A shared clue is stored once for the party; a personal clue once
## per character. Returns true when it was new.
func discover(clue_id: StringName, scope: HllClue.Scope, character: StringName, day: int) -> bool:
	if has_clue(clue_id, character):
		return false
	if clues.size() >= MAX_CLUES:
		return false
	(
		clues
		. append(
			{
				"id": String(clue_id),
				"day": day,
				"by": String(character),
				"scope": int(scope),
			}
		)
	)
	return true


## True when `character` can see the clue: it is shared, or they found it.
func has_clue(clue_id: StringName, character: StringName) -> bool:
	for entry in clues:
		if entry["id"] != String(clue_id):
			continue
		if int(entry["scope"]) == HllClue.Scope.SHARED or entry["by"] == String(character):
			return true
	return false


## True when the party has the clue as a shared one.
func has_shared_clue(clue_id: StringName) -> bool:
	for entry in clues:
		if entry["id"] == String(clue_id) and int(entry["scope"]) == HllClue.Scope.SHARED:
			return true
	return false


## How many different clues of `objective_id` the party holds (shared or personal).
func clues_found(registry: HllRegistry, objective_id: StringName) -> int:
	var seen: Dictionary = {}
	for entry in clues:
		var clue := registry.get_resource(HllContent.KIND_CLUE, StringName(entry["id"])) as HllClue
		if clue != null and clue.objective == objective_id:
			seen[entry["id"]] = true
	return seen.size()


## True when the objective has enough clues to be solved.
func is_solvable(registry: HllRegistry, objective_id: StringName) -> bool:
	var objective := registry.get_resource(HllContent.KIND_OBJECTIVE, objective_id) as HllObjective
	return objective != null and clues_found(registry, objective_id) >= objective.clues_needed


# --- narration --------------------------------------------------------------------


func mark_narrated(line_id: StringName) -> bool:
	if narrated.has(String(line_id)) or narrated.size() >= MAX_NARRATED:
		return false
	narrated.append(String(line_id))
	return true


func was_narrated(line_id: StringName) -> bool:
	return narrated.has(String(line_id))


# --- view -------------------------------------------------------------------------


## What `character` sees: every opened objective with the clues they can see. Undiscovered
## clues and objectives that never opened are absent, and so is how many remain.
## Result: Array of {id, title, text, state, found, clues: [{id, title, text, shared}]},
## in the order the objectives opened.
func view(registry: HllRegistry, character: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array[String] = []
	for id: String in objectives:
		ids.append(id)
	ids.sort_custom(
		func(a: String, b: String) -> bool:
			var da := int((objectives[a] as Dictionary)["day"])
			var db := int((objectives[b] as Dictionary)["day"])
			return da < db if da != db else a < b
	)
	for id in ids:
		var objective := (
			registry.get_resource(HllContent.KIND_OBJECTIVE, StringName(id)) as HllObjective
		)
		if objective == null:
			continue
		var shown: Array[Dictionary] = []
		for entry in clues:
			var clue := (
				registry.get_resource(HllContent.KIND_CLUE, StringName(entry["id"])) as HllClue
			)
			if clue == null or clue.objective != objective.id:
				continue
			if not has_clue(clue.id, character):
				continue
			if _already_listed(shown, clue.id):
				continue
			(
				shown
				. append(
					{
						"id": clue.id,
						"title": clue.title,
						"text": clue.text,
						"shared": clue.scope == HllClue.Scope.SHARED,
					}
				)
			)
		(
			out
			. append(
				{
					"id": objective.id,
					"title": objective.title,
					"text": objective.text,
					"state": objective_state(objective.id),
					"found": shown.size(),
					"clues": shown,
				}
			)
		)
	return out


static func _already_listed(shown: Array[Dictionary], clue_id: StringName) -> bool:
	for item in shown:
		if item["id"] == clue_id:
			return true
	return false


# --- saving -----------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"objectives": objectives.duplicate(true),
		"clues": clues.duplicate(true),
		"narrated": narrated.duplicate(),
		"pending": pending.duplicate(true),
	}


## Replaces the journal with saved data. Nothing changes and the problem is returned
## when the data does not fit the schema.
func restore(data: Variant) -> String:
	if not data is Dictionary:
		return "story journal must be an object"
	var problem := HllSchema.validate(HllSaveCodec.plain_data(data), schema())
	if not problem.is_empty():
		return problem
	var saved: Dictionary = HllSaveCodec.revive(HllSaveCodec.plain_data(data))
	objectives = (saved["objectives"] as Dictionary).duplicate(true)
	clues.clear()
	for entry: Dictionary in saved["clues"]:
		clues.append(entry)
	narrated.clear()
	for line: String in saved["narrated"]:
		narrated.append(line)
	pending = (saved.get("pending", {}) as Dictionary).duplicate(true)
	return ""


static func from_dict(data: Variant) -> HllStoryJournal:
	var journal := HllStoryJournal.new()
	if not journal.restore(data).is_empty():
		return HllStoryJournal.new()
	return journal


## The schema of the saved form. HllSaveCodec uses it for the `story` part of a campaign.
static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required": ["version", "objectives", "clues", "narrated"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1000},
			"objectives":
			{
				"type": "dict",
				"max": MAX_OBJECTIVES,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["state", "day"],
					"fields":
					{
						"state":
						{
							"type": "string",
							"pattern": "^(active|done|failed|interrupted)$",
						},
						"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
					},
				},
			},
			"clues":
			{
				"type": "array",
				"max": MAX_CLUES,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "day", "by", "scope"],
					"fields":
					{
						"id": id_text,
						"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
						"by": {"type": "string", "max": 64},
						"scope": {"type": "int", "min": 0, "max": 1},
					},
				},
			},
			"narrated": {"type": "array", "max": MAX_NARRATED, "items": id_text},
			"pending":
			{
				"type": "dict",
				"strict": true,
				"fields":
				{
					"storylet": id_text,
					"phase": {"type": "int", "min": 0, "max": 4},
				},
			},
		},
	}
