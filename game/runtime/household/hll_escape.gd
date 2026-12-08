class_name HllEscape
extends RefCounted
## The cooperative crib escape at sunset and the return at dawn (issue #26).
##
## Each baby is in one stage. Sunset: in the crib, climbing out (a few steps, a free
## teammate can add steps), on the nursery floor, hiding in the toy chest, or out of the
## nursery. The parent checks the nursery on a schedule that depends on suspicion. A check
## finds a climbing or floor baby; a hiding baby is missed; an empty crib with no decoy
## (a blanket left in it) raises the alarm for that baby, whether it hid or left.
##
## Dawn: every baby that was out must get back to its crib. Back before the parent's
## wake-up check, and never alarmed, is a clean return. Later, or already alarmed, is a
## detected one. The dawn is played whether the night was won or lost, because the
## state needed here (who is out) does not depend on the battle.
##
## Pure: all times are seconds of the current phase, supplied by the caller.

enum Stage {
	IN_CRIB,
	CLIMBING,
	FLOOR,
	HIDING,
	OUT,
	RETURNING,
	HOME_CLEAN,
	HOME_DETECTED,
}

## Stages from which a baby counts as free to help a teammate.
const FREE_STAGES: Array[Stage] = [Stage.FLOOR, Stage.HIDING, Stage.OUT]

var stages: Dictionary[StringName, Stage] = {}
var steps: Dictionary[StringName, int] = {}
## Babies whose empty crib the parent has already noticed.
var alarmed: Array[StringName] = []
var last_climb: Dictionary[StringName, int] = {}
var last_assist: Dictionary[StringName, int] = {}
## Second of the next scheduled nursery check, or -1 when the parent is not checking.
var next_check: int = -1
## Dawn: second the parent wakes and checks, and whether that check has happened.
var wake_second: int = 0
var wake_done: bool = false
## Per baby result of the dawn: {actor, result, why}. Filled as babies get home.
var dawn_results: Array[Dictionary] = []

var _tuning: HllHouseholdTuning


func _init(p_tuning: HllHouseholdTuning) -> void:
	_tuning = p_tuning


func add_actor(actor: StringName) -> void:
	if not stages.has(actor):
		stages[actor] = Stage.IN_CRIB
		steps[actor] = 0


func remove_actor(actor: StringName) -> void:
	stages.erase(actor)
	steps.erase(actor)
	last_climb.erase(actor)
	last_assist.erase(actor)
	alarmed.erase(actor)


func stage_of(actor: StringName) -> Stage:
	return stages.get(actor, Stage.IN_CRIB)


func is_free(actor: StringName) -> bool:
	return FREE_STAGES.has(stage_of(actor))


## Sunset begins: everyone starts in the crib and the parent schedules the first check.
func begin_sunset(check_interval: int) -> void:
	for actor in stages:
		stages[actor] = Stage.IN_CRIB
		steps[actor] = 0
	alarmed.clear()
	last_climb.clear()
	last_assist.clear()
	dawn_results.clear()
	wake_done = false
	next_check = _tuning.first_check_seconds if check_interval > 0 else -1


## The sunset ended with the baby caught in bed: everyone goes back to the crib.
func put_all_in_crib() -> void:
	for actor in stages:
		stages[actor] = Stage.IN_CRIB
		steps[actor] = 0
	next_check = -1


## One climbing step, at most one per second. Returns "" or the reason it was refused.
func climb(actor: StringName, second: int) -> String:
	var stage := stage_of(actor)
	if stage != Stage.IN_CRIB and stage != Stage.CLIMBING:
		return "already out of the crib"
	if last_climb.get(actor, -1) == second:
		return "one step at a time"
	last_climb[actor] = second
	_add_steps(actor, 1)
	return ""


## A free teammate adds steps to a baby still in or climbing out of the crib.
func assist(helper: StringName, target: StringName, second: int) -> String:
	if helper == target:
		return "a baby cannot help itself"
	if not is_free(helper):
		return "only a baby who is out of the crib can help"
	var stage := stage_of(target)
	if stage != Stage.IN_CRIB and stage != Stage.CLIMBING:
		return "that baby is already out"
	var ready_at: int = int(last_assist.get(helper, -1000000)) + _tuning.assist_cooldown_seconds
	if second < ready_at:
		return "still catching their breath"
	last_assist[helper] = second
	_add_steps(target, _tuning.assist_steps)
	return ""


func hide(actor: StringName) -> String:
	if stage_of(actor) != Stage.FLOOR:
		return "only a baby on the nursery floor can hide"
	stages[actor] = Stage.HIDING
	return ""


func unhide(actor: StringName) -> String:
	if stage_of(actor) != Stage.HIDING:
		return "not hiding"
	stages[actor] = Stage.FLOOR
	return ""


## The host reports which room the baby is in. Leaving the nursery from the floor is
## getting out; coming back to it at sunset is coming back to help.
func report_room(actor: StringName, room: StringName, phase: int) -> void:
	var stage := stage_of(actor)
	if phase == Phase.Id.SUNSET:
		if stage == Stage.FLOOR and room != &"nursery":
			stages[actor] = Stage.OUT
		elif stage == Stage.OUT and room == &"nursery":
			stages[actor] = Stage.FLOOR


## The parent checks the nursery. `decoys` are babies with a decoy in their crib.
## Returns events {actor, kind} with kind "seen_escaping", "fooled" or "empty_crib" (the
## last also has `hidden`: true for a baby the parent did not see). A seen baby goes back
## to the crib; an empty crib with no decoy alarms the parent.
func parent_check(decoys: Array[StringName]) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for actor in _sorted():
		match stage_of(actor):
			Stage.CLIMBING, Stage.FLOOR:
				stages[actor] = Stage.IN_CRIB
				steps[actor] = 0
				events.append({"actor": actor, "kind": &"seen_escaping"})
			Stage.HIDING, Stage.OUT:
				if decoys.has(actor):
					events.append({"actor": actor, "kind": &"fooled"})
				else:
					if not alarmed.has(actor):
						alarmed.append(actor)
					var hidden := stage_of(actor) == Stage.HIDING
					events.append({"actor": actor, "kind": &"empty_crib", "hidden": hidden})
	return events


## Dawn begins. Babies out of the crib must return; the parent wakes at `wake`.
## Returns the number of babies that must return.
func begin_dawn(wake: int) -> int:
	wake_second = wake
	wake_done = false
	dawn_results.clear()
	var count := 0
	for actor in _sorted():
		match stage_of(actor):
			Stage.IN_CRIB:
				dawn_results.append(
					{"actor": actor, "result": &"stayed_in", "why": "Never left the crib."}
				)
			_:
				stages[actor] = Stage.RETURNING
				count += 1
	next_check = -1
	return count


## The parent's wake-up check happens. Babies still out can now only be found.
func wake_check() -> void:
	wake_done = true


## A baby reaches its crib at dawn. Returns the result {actor, result, why}, or an empty
## dictionary when it was not returning.
func return_home(actor: StringName, _second: int) -> Dictionary:
	if stage_of(actor) != Stage.RETURNING:
		return {}
	var result: Dictionary
	if alarmed.has(actor):
		stages[actor] = Stage.HOME_DETECTED
		result = {
			"actor": actor,
			"result": &"detected",
			"why": "The parent had already found the empty crib.",
		}
	elif wake_done:
		stages[actor] = Stage.HOME_DETECTED
		result = {"actor": actor, "result": &"detected", "why": "Back after the parent woke up."}
	else:
		stages[actor] = Stage.HOME_CLEAN
		result = {"actor": actor, "result": &"clean", "why": "Back in the crib before anyone woke."}
	dawn_results.append(result)
	return result


## The dawn ran out. Anyone still outside is found. Returns their results.
func close_dawn() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for actor in _sorted():
		if stage_of(actor) == Stage.RETURNING:
			stages[actor] = Stage.HOME_DETECTED
			var result := {
				"actor": actor,
				"result": &"late",
				"why": "Still outside when the morning ran out.",
			}
			dawn_results.append(result)
			out.append(result)
	return out


func dawn_resolved() -> bool:
	for actor in stages:
		if stage_of(actor) == Stage.RETURNING:
			return false
	return true


func to_dict() -> Dictionary:
	var saved_stages: Dictionary = {}
	var saved_steps: Dictionary = {}
	for actor in _sorted():
		saved_stages[String(actor)] = int(stages[actor])
		saved_steps[String(actor)] = steps[actor]
	var results: Array = []
	for result in dawn_results:
		results.append(
			{
				"actor": String(result["actor"]),
				"result": String(result["result"]),
				"why": result["why"]
			}
		)
	var names: Array = []
	for actor in alarmed:
		names.append(String(actor))
	return {
		"stages": saved_stages,
		"steps": saved_steps,
		"alarmed": names,
		"next_check": next_check,
		"wake_second": wake_second,
		"wake_done": wake_done,
		"dawn_results": results,
	}


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": "^[a-z][a-z0-9_]{0,63}$"}
	return {
		"type": "dict",
		"strict": true,
		"required":
		["stages", "steps", "alarmed", "next_check", "wake_second", "wake_done", "dawn_results"],
		"fields":
		{
			"stages":
			{
				"type": "dict",
				"max": HllHouseholdEngine.MAX_BABIES,
				"key_max": 64,
				"values": {"type": "int", "min": 0, "max": Stage.size() - 1},
			},
			"steps":
			{
				"type": "dict",
				"max": HllHouseholdEngine.MAX_BABIES,
				"key_max": 64,
				"values": {"type": "int", "min": 0, "max": 100},
			},
			"alarmed": {"type": "array", "max": HllHouseholdEngine.MAX_BABIES, "items": id_text},
			"next_check": {"type": "int", "min": -1, "max": 1000000},
			"wake_second": {"type": "int", "min": 0, "max": 1000000},
			"wake_done": {"type": "bool"},
			"dawn_results":
			{
				"type": "array",
				"max": HllHouseholdEngine.MAX_BABIES,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["actor", "result", "why"],
					"fields":
					{
						"actor": id_text,
						"result": {"type": "string", "max": 32},
						"why": {"type": "string", "max": 200},
					},
				},
			},
		},
	}


## Replaces the state from saved data. Babies not in this household are ignored.
## Returns "" or the problem; nothing changes on a problem.
func restore(data: Dictionary) -> String:
	var problem := HllSchema.validate(data, schema())
	if not problem.is_empty():
		return problem
	var loaded_stages: Dictionary[StringName, Stage] = {}
	var loaded_steps: Dictionary[StringName, int] = {}
	for actor in stages:
		var key := String(actor)
		loaded_stages[actor] = data["stages"].get(key, int(Stage.IN_CRIB)) as Stage
		loaded_steps[actor] = clampi(int(data["steps"].get(key, 0)), 0, _tuning.climb_steps)
	var loaded_alarmed: Array[StringName] = []
	for text: String in data["alarmed"]:
		if stages.has(StringName(text)):
			loaded_alarmed.append(StringName(text))
	var loaded_results: Array[Dictionary] = []
	for entry: Dictionary in data["dawn_results"]:
		(
			loaded_results
			. append(
				{
					"actor": StringName(entry["actor"]),
					"result": StringName(entry["result"]),
					"why": entry["why"],
				}
			)
		)
	stages = loaded_stages
	steps = loaded_steps
	alarmed = loaded_alarmed
	dawn_results = loaded_results
	next_check = int(data["next_check"])
	wake_second = int(data["wake_second"])
	wake_done = bool(data["wake_done"])
	last_climb.clear()
	last_assist.clear()
	return ""


func _add_steps(actor: StringName, count: int) -> void:
	steps[actor] = mini(steps.get(actor, 0) + count, _tuning.climb_steps)
	stages[actor] = Stage.FLOOR if steps[actor] >= _tuning.climb_steps else Stage.CLIMBING


func _sorted() -> Array[StringName]:
	var out: Array[StringName] = []
	for actor in stages:
		out.append(actor)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out
