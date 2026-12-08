class_name HllSuspicion
extends RefCounted
## How closely the household watches the baby, and why.
##
## One number (0 to the tuning maximum) changes only through `add`, and every change
## is recorded with its cause, its size and a sentence for the player. Nothing here
## reads a clock: the caller says how many seconds passed. The value carries over
## from phase to phase and day to day (`carry_to_new_day`), so a daytime mistake is
## still there at sunset.

## Every cause the rules can raise. Each needs a delta and a reason in the tuning.
const CAUSES: Array[StringName] = [
	&"noise_crash",
	&"noise_cry",
	&"noise_climb",
	&"noise_toy",
	&"seen_mischief",
	&"missing_item",
	&"put_back",
	&"nap_relief",
	&"calm_decay",
	&"day_carry",
	&"seen_escaping",
	&"empty_crib",
	&"late_return",
	&"detected_return",
	&"clean_return",
	&"story_choice",
]
## Causes that are not a fixed delta from the tuning: decay, carry-over and a story choice's
## own change are computed.
const COMPUTED: Array[StringName] = [&"calm_decay", &"day_carry", &"story_choice"]
const LOG_LIMIT: int = 48

var value: float = 0.0
## Whole seconds since suspicion last rose. Decay only starts after a calm spell.
var calm_seconds: int = 0
## Newest last. Each: {seq, day, phase, cause, delta, value, reason}.
var log: Array[Dictionary] = []
var seq: int = 0

var _tuning: HllHouseholdTuning


func _init(p_tuning: HllHouseholdTuning) -> void:
	_tuning = p_tuning


func tier() -> int:
	return _tuning.tier_of(value)


## Raises or lowers suspicion for a cause and returns the log entry. `scale` lets a
## caller count a cause more than once (for example two missing items). A change that
## would not move the value (already at a limit) is still logged so the player can see
## why nothing happened, but marked with delta 0.
func add(cause: StringName, day: int, phase: int, scale: float = 1.0) -> Dictionary:
	var raw: float = _tuning.cause_deltas.get(cause, 0.0) * scale
	return _apply(cause, raw, day, phase)


## Applies a computed change (decay, carry-over) under a named cause.
func add_amount(cause: StringName, amount: float, day: int, phase: int) -> Dictionary:
	return _apply(cause, amount, day, phase)


## One second of calm: after the calm spell suspicion drains. Returns the log entry, or an
## empty dictionary when nothing changed. Decay is logged only once per drained whole point
## so the log stays readable.
func calm_tick(day: int, phase: int, extra_decay: float = 0.0) -> Dictionary:
	calm_seconds += 1
	if calm_seconds <= _tuning.calm_before_decay_seconds or value <= 0.0:
		return {}
	var drain: float = _tuning.decay_per_second * (1.0 + extra_decay)
	var before := value
	value = HllHouseholdTuning.quantize(maxf(value - drain, 0.0))
	if floorf(before) == floorf(value):
		return {}
	return _record(&"calm_decay", value - before, day, phase)


## Keeps `carry_fraction` of the value for the next day.
func carry_to_new_day(day: int) -> Dictionary:
	var kept: float = value * _tuning.carry_fraction
	return _apply(&"day_carry", kept - value, day, Phase.Id.DAY)


func recent(count: int = 5) -> Array[Dictionary]:
	var start := maxi(log.size() - count, 0)
	var out: Array[Dictionary] = []
	for i in range(start, log.size()):
		out.append(log[i].duplicate())
	return out


func to_dict() -> Dictionary:
	return {"value": value, "calm_seconds": calm_seconds, "seq": seq, "log": log.duplicate(true)}


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["value", "calm_seconds", "seq", "log"],
		"fields":
		{
			"value": {"type": "number", "min": 0.0, "max": 1000.0},
			"calm_seconds": {"type": "int", "min": 0, "max": 1000000},
			"seq": {"type": "int", "min": 0, "max": 1000000000},
			"log":
			{
				"type": "array",
				"max": LOG_LIMIT,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["seq", "day", "phase", "cause", "delta", "value", "reason"],
					"fields":
					{
						"seq": {"type": "int", "min": 0, "max": 1000000000},
						"day": {"type": "int", "min": 0, "max": 100000},
						"phase": {"type": "int", "min": 0, "max": 4},
						"cause": {"type": "string", "pattern": "^[a-z][a-z0-9_]{0,63}$"},
						"delta": {"type": "number", "min": -1000.0, "max": 1000.0},
						"value": {"type": "number", "min": 0.0, "max": 1000.0},
						"reason": {"type": "string", "max": 200},
					},
				},
			},
		},
	}


## Replaces the state from saved data. `data` must already satisfy `schema()`; the
## value is still clamped to this tuning. Returns "" or the problem.
func restore(data: Dictionary) -> String:
	var problem := HllSchema.validate(data, schema())
	if not problem.is_empty():
		return problem
	value = HllHouseholdTuning.quantize(clampf(float(data["value"]), 0.0, _tuning.suspicion_max))
	calm_seconds = int(data["calm_seconds"])
	seq = int(data["seq"])
	log.clear()
	for entry: Dictionary in data["log"]:
		var copy := entry.duplicate()
		copy["cause"] = StringName(copy["cause"])
		copy["delta"] = float(copy["delta"])
		copy["value"] = float(copy["value"])
		log.append(copy)
	return ""


func _apply(cause: StringName, amount: float, day: int, phase: int) -> Dictionary:
	var before := value
	value = HllHouseholdTuning.quantize(clampf(value + amount, 0.0, _tuning.suspicion_max))
	if value > before:
		calm_seconds = 0
	return _record(cause, value - before, day, phase)


func _record(cause: StringName, delta: float, day: int, phase: int) -> Dictionary:
	var text: String = _tuning.cause_reasons.get(cause, String(cause))
	var merged := _merge_decay(cause, delta, day, phase, text)
	if not merged.is_empty():
		return merged
	seq += 1
	var shown := "%+d" % int(roundf(delta))
	delta = HllHouseholdTuning.quantize(delta)
	var entry: Dictionary = {
		"seq": seq,
		"day": day,
		"phase": phase,
		"cause": cause,
		"delta": delta,
		"value": value,
		"reason": text.format({"delta": shown}),
	}
	log.append(entry)
	if log.size() > LOG_LIMIT:
		log.pop_front()
	return entry.duplicate()


## Quiet seconds drain a little at a time. Folding consecutive drains into one entry keeps
## the real causes in the log instead of pushing them out. Returns the merged entry, or an
## empty dictionary when the change is not a drain that follows a drain.
func _merge_decay(
	cause: StringName, delta: float, day: int, phase: int, text: String
) -> Dictionary:
	if cause != &"calm_decay" or log.is_empty():
		return {}
	var last: Dictionary = log[log.size() - 1]
	if last["cause"] != &"calm_decay" or last["day"] != day or last["phase"] != phase:
		return {}
	last["delta"] = HllHouseholdTuning.quantize(float(last["delta"]) + delta)
	last["value"] = value
	last["reason"] = text.format({"delta": "%+d" % int(roundf(last["delta"]))})
	return last.duplicate()
