class_name HllEffectsCatalogue
extends RefCounted
## The effects content as lookups: activities, rules, states and the grammar, found by id
## and never by file order. Built from a registry, so tests can build one from their own
## small content.

static var _shared: HllEffectsCatalogue = null

var grammar: HllEffectGrammar
var _activities: Dictionary[StringName, HllEffectActivity] = {}
var _rules: Dictionary[StringName, HllEffectRule] = {}
var _states: Dictionary[StringName, HllEffectState] = {}


## The catalogue of `registry`, or of the shipped content when none is given.
static func from_registry(registry: HllRegistry) -> HllEffectsCatalogue:
	var out := HllEffectsCatalogue.new()
	for id in registry.ids(HllEffectsContent.KIND_ACTIVITY):
		out._activities[id] = (
			registry.get_resource(HllEffectsContent.KIND_ACTIVITY, id) as HllEffectActivity
		)
	for id in registry.ids(HllEffectsContent.KIND_RULE):
		out._rules[id] = registry.get_resource(HllEffectsContent.KIND_RULE, id) as HllEffectRule
	for id in registry.ids(HllEffectsContent.KIND_STATE):
		out._states[id] = registry.get_resource(HllEffectsContent.KIND_STATE, id) as HllEffectState
	var grammar_ids := registry.ids(HllEffectsContent.KIND_GRAMMAR)
	if not grammar_ids.is_empty():
		out.grammar = (
			registry.get_resource(HllEffectsContent.KIND_GRAMMAR, grammar_ids[0])
			as HllEffectGrammar
		)
	return out


## The shipped content, built once.
static func shared() -> HllEffectsCatalogue:
	if _shared == null:
		_shared = from_registry(HllContent.shared())
	return _shared


func activity(id: StringName) -> HllEffectActivity:
	return _activities.get(id)


func rule(id: StringName) -> HllEffectRule:
	return _rules.get(id)


func state(id: StringName) -> HllEffectState:
	return _states.get(id)


func has_activity(id: StringName) -> bool:
	return _activities.has(id)


func rule_ids() -> Array[StringName]:
	return sorted_ids(_rules.keys())


func state_ids() -> Array[StringName]:
	return sorted_ids(_states.keys())


func activity_ids() -> Array[StringName]:
	return sorted_ids(_activities.keys())


## Activities a household verb (with the kind of item it involved) counts as, by id.
func activities_for(verb: StringName, item_kind: StringName) -> Array[HllEffectActivity]:
	var out: Array[HllEffectActivity] = []
	for id in activity_ids():
		if _activities[id].matches_verb(verb, item_kind):
			out.append(_activities[id])
	return out


## Combo states, sorted by id.
func combos() -> Array[HllEffectState]:
	var out: Array[HllEffectState] = []
	for id in state_ids():
		if _states[id].is_combo():
			out.append(_states[id])
	return out


static func sorted_ids(keys: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for key: StringName in keys:
		out.append(key)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
