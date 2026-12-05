class_name CampaignState
extends RefCounted
## Shared campaign state. The host owns the only writable copy.
## Every system reads and writes plain "qualities" here, so day actions,
## story selection, battles and memory all talk through one place.

signal quality_changed(key: StringName, old_value: Variant, new_value: Variant)

const SAVE_VERSION: int = 1

var qualities: Dictionary = {}
var journal: Array[Dictionary] = []
var rng_seed: int = 0
var day_index: int = 0


func get_q(key: StringName, default: Variant = 0) -> Variant:
	return qualities.get(key, default)


func set_q(key: StringName, value: Variant) -> void:
	var old: Variant = qualities.get(key)
	if old == value:
		return
	qualities[key] = value
	quality_changed.emit(key, old, value)


func add_q(key: StringName, amount: float) -> void:
	set_q(key, float(get_q(key, 0.0)) + amount)


func has_flag(key: StringName) -> bool:
	return bool(get_q(key, false))


func log_event(kind: StringName, id: StringName, data: Dictionary = {}) -> void:
	journal.append({"day": day_index, "kind": kind, "id": id, "data": data})


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"qualities": qualities.duplicate(true),
		"journal": journal.duplicate(true),
		"rng_seed": rng_seed,
		"day_index": day_index,
	}


static func from_dict(data: Dictionary) -> CampaignState:
	var state := CampaignState.new()
	state.qualities = data.get("qualities", {}).duplicate(true)
	for entry: Dictionary in data.get("journal", []):
		state.journal.append(entry)
	state.rng_seed = int(data.get("rng_seed", 0))
	state.day_index = int(data.get("day_index", 0))
	return state
