class_name HllEndingCatalogue
extends RefCounted
## The ending content read from an HllRegistry: reputation axes, the actions that move
## them, ending cores and epilogue beats. HllContent declares these kinds with
## `declare_kinds` and reads them with `scan`, so they are checked and localized with the
## rest of the content.

const KIND_AXIS: StringName = &"rep_axis"
const KIND_ACTION: StringName = &"rep_action"
const KIND_ENDING: StringName = &"ending"
const KIND_BEAT: StringName = &"epilogue_beat"

const AXIS_DIR: String = "res://game/data/story/endings/axes"
const ACTION_DIR: String = "res://game/data/story/endings/actions"
const ENDING_DIR: String = "res://game/data/story/endings/cores"
const BEAT_DIR: String = "res://game/data/story/endings/beats"

static var _shared: HllEndingCatalogue = null

## id -> HllReputationAxis
var axes: Dictionary = {}
## id -> HllReputationAction
var actions: Dictionary = {}
## id -> HllEnding
var endings: Dictionary = {}
## id -> HllEpilogueBeat
var beats: Dictionary = {}
## trigger -> action id. A trigger claimed by two actions is left out (the validator
## reports it).
var by_trigger: Dictionary = {}


static func declare_kinds(registry: HllRegistry) -> void:
	registry.declare(KIND_AXIS, &"HllReputationAxis", Callable(), _axis_texts)
	registry.declare(KIND_ACTION, &"HllReputationAction", _action_refs, _action_texts)
	registry.declare(KIND_ENDING, &"HllEnding", _ending_refs, _ending_texts)
	registry.declare(KIND_BEAT, &"HllEpilogueBeat", _beat_refs, _beat_texts)


static func scan(registry: HllRegistry) -> void:
	registry.scan_dir(KIND_AXIS, AXIS_DIR)
	registry.scan_dir(KIND_ACTION, ACTION_DIR)
	registry.scan_dir(KIND_ENDING, ENDING_DIR)
	registry.scan_dir(KIND_BEAT, BEAT_DIR)


static func from_registry(registry: HllRegistry) -> HllEndingCatalogue:
	var out := HllEndingCatalogue.new()
	for id in registry.ids(KIND_AXIS):
		out.axes[id] = registry.get_resource(KIND_AXIS, id)
	for id in registry.ids(KIND_ACTION):
		out.actions[id] = registry.get_resource(KIND_ACTION, id)
	for id in registry.ids(KIND_ENDING):
		out.endings[id] = registry.get_resource(KIND_ENDING, id)
	for id in registry.ids(KIND_BEAT):
		out.beats[id] = registry.get_resource(KIND_BEAT, id)
	out._index_triggers()
	return out


## The catalogue of the shipped content, read once.
static func shared() -> HllEndingCatalogue:
	if _shared == null:
		_shared = from_registry(HllContent.shared())
	return _shared


func _index_triggers() -> void:
	var claimed: Dictionary = {}
	for id: StringName in action_ids():
		for trigger in (actions[id] as HllReputationAction).triggers:
			claimed[trigger] = int(claimed.get(trigger, 0)) + 1
			by_trigger[trigger] = id
	for trigger: StringName in claimed:
		if int(claimed[trigger]) > 1:
			by_trigger.erase(trigger)


func axis_ids() -> Array[StringName]:
	return sorted_ids(axes)


func action_ids() -> Array[StringName]:
	return sorted_ids(actions)


func ending_ids() -> Array[StringName]:
	return sorted_ids(endings)


func beat_ids(subject: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in sorted_ids(beats):
		if (beats[id] as HllEpilogueBeat).subject == subject:
			out.append(id)
	return out


## Every tag some action carries, sorted.
func tag_ids() -> Array[StringName]:
	var seen: Dictionary = {}
	for id: StringName in actions:
		for tag in (actions[id] as HllReputationAction).tags:
			seen[tag] = true
	return sorted_ids(seen)


## The fallback ending's id, or &"" when there is not exactly one.
func fallback_id() -> StringName:
	var found: Array[StringName] = []
	for id in ending_ids():
		if (endings[id] as HllEnding).fallback:
			found.append(id)
	return found[0] if found.size() == 1 else &""


func ending(id: StringName) -> HllEnding:
	return endings.get(id) as HllEnding


func action(id: StringName) -> HllReputationAction:
	return actions.get(id) as HllReputationAction


## A text of a Resource in the current language, with the authored text as the fallback.
static func localized(kind: StringName, id: StringName, field: String, source: String) -> String:
	return HllContent.locale().text(HllRegistry.loc_key(kind, id, field), source)


static func sorted_ids(table: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for key: Variant in table:
		out.append(StringName(str(key)))
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func _axis_refs_of(table: Dictionary, field: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for axis: Variant in table:
		out.append({"kind": KIND_AXIS, "id": StringName(str(axis)), "field": field})
	return out


static func _condition_refs(conditions: Array[Dictionary], field: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cond in conditions:
		if cond.has("axis"):
			out.append({"kind": KIND_AXIS, "id": StringName(str(cond["axis"])), "field": field})
	return out


static func _axis_texts(resource: Resource) -> Dictionary:
	var axis := resource as HllReputationAxis
	return {"title": axis.title, "low_word": axis.low_word, "high_word": axis.high_word}


static func _action_refs(resource: Resource) -> Array[Dictionary]:
	return _axis_refs_of((resource as HllReputationAction).deltas, "deltas")


static func _action_texts(resource: Resource) -> Dictionary:
	return {"memory": (resource as HllReputationAction).memory}


static func _ending_refs(resource: Resource) -> Array[Dictionary]:
	var ending_res := resource as HllEnding
	var out := _axis_refs_of(ending_res.affinity, "affinity")
	out.append_array(_condition_refs(ending_res.requirements, "requirements"))
	return out


static func _ending_texts(resource: Resource) -> Dictionary:
	var ending_res := resource as HllEnding
	return {
		"title": ending_res.title,
		"core_a": ending_res.core_a,
		"core_b": ending_res.core_b,
		"core_c": ending_res.core_c,
	}


static func _beat_refs(resource: Resource) -> Array[Dictionary]:
	var beat := resource as HllEpilogueBeat
	var out := _condition_refs(beat.conditions, "conditions")
	for id in beat.endings:
		out.append({"kind": KIND_ENDING, "id": id, "field": "endings"})
	return out


static func _beat_texts(resource: Resource) -> Dictionary:
	return {"text": (resource as HllEpilogueBeat).text}


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
