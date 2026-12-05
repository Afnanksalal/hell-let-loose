class_name HllEffectsContent
extends RefCounted
## Where the effects content lives and how the registry reads it (D130, D138).
##
## `HllContent` calls `declare_into` and `scan_into` so the effects kinds are part of the one
## registry, the one localization catalogue and the one smoke test. The skills a state lends
## are moves, statuses and team combos of kinds of their own, so the shipped baby moves,
## statuses and combos stay exactly what they were. `HllEffectsBattle` adds them to the battle
## engine's tables.

const KIND_ACTIVITY: StringName = &"effect_activity"
const KIND_RULE: StringName = &"effect_rule"
const KIND_STATE: StringName = &"effect_state"
const KIND_GRAMMAR: StringName = &"effect_grammar"
## The moves, statuses and team combos the states lend. They are kinds of their own, so the
## shipped baby moves, statuses and combos stay what they were; `HllEffectsBattle` adds them to
## the battle engine's tables for a night.
const KIND_MOVE: StringName = &"effect_move"
const KIND_STATUS: StringName = &"effect_status"
const KIND_COMBO: StringName = &"effect_combo"

const ACTIVITY_DIR: String = "res://game/data/effects/activities"
const RULE_DIR: String = "res://game/data/effects/rules"
const STATE_DIR: String = "res://game/data/effects/states"
const GRAMMAR_DIR: String = "res://game/data/effects/grammar"
const MOVE_DIR: String = "res://game/data/effects/moves"
const STATUS_DIR: String = "res://game/data/effects/statuses"
const COMBO_DIR: String = "res://game/data/effects/combos"


## Declares the effects kinds in `registry`.
static func declare_into(registry: HllRegistry) -> void:
	registry.declare(KIND_ACTIVITY, &"HllEffectActivity", Callable(), _activity_texts)
	registry.declare(KIND_RULE, &"HllEffectRule", _rule_refs, _rule_texts)
	registry.declare(KIND_STATE, &"HllEffectState", _state_refs, _state_texts)
	registry.declare(KIND_GRAMMAR, &"HllEffectGrammar", Callable(), _grammar_texts)
	registry.declare(KIND_MOVE, &"HllMove", _move_refs, _move_texts)
	registry.declare(KIND_STATUS, &"HllStatus", Callable(), _status_texts)
	registry.declare(KIND_COMBO, &"HllCombo", _combo_refs, _combo_texts)


## Reads every effects Resource, including the moves, statuses and team combos the states use.
static func scan_into(registry: HllRegistry) -> void:
	registry.scan_dir(KIND_ACTIVITY, ACTIVITY_DIR)
	registry.scan_dir(KIND_RULE, RULE_DIR)
	registry.scan_dir(KIND_STATE, STATE_DIR)
	registry.scan_dir(KIND_GRAMMAR, GRAMMAR_DIR)
	registry.scan_dir(KIND_MOVE, MOVE_DIR)
	registry.scan_dir(KIND_STATUS, STATUS_DIR)
	registry.scan_dir(KIND_COMBO, COMBO_DIR)


static func _activity_texts(resource: Resource) -> Dictionary:
	var activity := resource as HllEffectActivity
	return {"name": activity.display_name, "hint": activity.hint}


static func _rule_refs(resource: Resource) -> Array[Dictionary]:
	var rule := resource as HllEffectRule
	var out: Array[Dictionary] = [{"kind": KIND_ACTIVITY, "id": rule.activity, "field": "activity"}]
	for blocker in rule.prevented_by:
		out.append({"kind": KIND_ACTIVITY, "id": blocker, "field": "prevented_by"})
	for state_id in rule.outcome_states:
		out.append({"kind": KIND_STATE, "id": state_id, "field": "outcome_states"})
	return out


static func _rule_texts(resource: Resource) -> Dictionary:
	var rule := resource as HllEffectRule
	return {"name": rule.display_name, "cause": rule.cause_text, "hint": rule.hint}


static func _state_refs(resource: Resource) -> Array[Dictionary]:
	var state := resource as HllEffectState
	var out: Array[Dictionary] = []
	for skill in state.skills:
		out.append({"kind": KIND_MOVE, "id": skill, "field": "skills"})
	for cure in state.cures:
		out.append({"kind": KIND_ACTIVITY, "id": cure, "field": "cures"})
	for part in state.fuses:
		out.append({"kind": KIND_STATE, "id": part, "field": "fuses"})
	return out


static func _state_texts(resource: Resource) -> Dictionary:
	var state := resource as HllEffectState
	var out: Dictionary = {
		"name": state.display_name,
		"icon": state.icon_text,
		"effect": state.effect_text,
		"cost": state.cost_text,
		"counter": state.counter_text,
		"flavor": state.flavor,
	}
	for i in state.gain_lines.size():
		out["gain_%d" % i] = state.gain_lines[i]
	return out


static func _grammar_texts(resource: Resource) -> Dictionary:
	var grammar := resource as HllEffectGrammar
	var out: Dictionary = {}
	for pool_id in HllEffectGrammar.POOLS:
		var entries := grammar.pool(pool_id)
		for i in entries.size():
			out["%s_%d" % [pool_id, i]] = entries[i]
	return out


static func _move_refs(resource: Resource) -> Array[Dictionary]:
	var move := resource as HllMove
	var out: Array[Dictionary] = []
	if move.status_id != &"":
		out.append({"kind": KIND_STATUS, "id": move.status_id, "field": "status_id"})
	return out


static func _move_texts(resource: Resource) -> Dictionary:
	var move := resource as HllMove
	return {"name": move.display_name, "flavor": move.flavor}


static func _status_texts(resource: Resource) -> Dictionary:
	var status := resource as HllStatus
	return {"name": status.display_name, "icon": status.icon_text, "flavor": status.flavor}


static func _combo_refs(resource: Resource) -> Array[Dictionary]:
	var combo := resource as HllCombo
	var out: Array[Dictionary] = [
		{"kind": KIND_MOVE, "id": combo.move_a, "field": "move_a"},
		{"kind": KIND_MOVE, "id": combo.move_b, "field": "move_b"},
	]
	if combo.status_id != &"":
		out.append({"kind": KIND_STATUS, "id": combo.status_id, "field": "status_id"})
	return out


static func _combo_texts(resource: Resource) -> Dictionary:
	var combo := resource as HllCombo
	return {"name": combo.display_name, "flavor": combo.flavor}
