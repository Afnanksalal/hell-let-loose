class_name HllBabyNeeds
extends RefCounted
## One baby's three needs: hunger, rest and comfort, each 0 (empty) to 1 (content).
##
## Needs are choices, not chores. They drain slowly, and a need that is already full is
## refused, so there is nothing to top up repeatedly. A low need has a bounded, readable
## cost (an occasional cry, a small battle penalty) and any one action recovers it. The
## number of cries per day is capped by the tuning, so interruptions cannot pile up.

const STATE_LOW: StringName = &"low"
const STATE_OK: StringName = &"ok"
const STATE_GOOD: StringName = &"good"

## need id -> level, 0..1
var levels: Dictionary[StringName, float] = {}
## action id -> second it was last used
var last_action: Dictionary[StringName, int] = {}
var cries_today: int = 0
var last_cry_second: int = -1000000
## While `second` is below this the baby is napping and cannot act.
var napping_until: int = 0

var _tuning: HllHouseholdTuning


func _init(p_tuning: HllHouseholdTuning) -> void:
	_tuning = p_tuning
	reset_for_day({})


## Starts a day. `overrides` replaces the starting level of a need (a rough night).
func reset_for_day(overrides: Dictionary) -> void:
	levels.clear()
	for need in HllHouseholdTuning.NEEDS:
		var start: float = _tuning.need_start.get(need, 1.0)
		levels[need] = HllHouseholdTuning.quantize(
			clampf(float(overrides.get(need, start)), 0.0, 1.0)
		)
	last_action.clear()
	cries_today = 0
	last_cry_second = -1000000
	napping_until = 0


## One second passes. A napping baby does not get hungrier or more tired.
func tick(second: int) -> void:
	if second < napping_until:
		return
	for need in HllHouseholdTuning.NEEDS:
		var drain: float = _tuning.need_decay_per_minute.get(need, 0.0) / 60.0
		levels[need] = HllHouseholdTuning.quantize(maxf(levels[need] - drain, 0.0))


func level(need: StringName) -> float:
	return levels.get(need, 0.0)


func state_of(need: StringName) -> StringName:
	var current := level(need)
	if current < _tuning.need_low_below:
		return STATE_LOW
	if current >= _tuning.need_good_from:
		return STATE_GOOD
	return STATE_OK


func is_napping(second: int) -> bool:
	return second < napping_until


## True when the need is below the "full" line, so an action would help.
func wants(need: StringName) -> bool:
	return level(need) < _tuning.need_full_from


func cooldown_left(action: StringName, second: int) -> int:
	if not last_action.has(action):
		return 0
	return maxi(last_action[action] + _tuning.action_cooldown_seconds - second, 0)


## Restores a need through an action. Returns {need, before, after, from_state,
## to_state}. The caller has already checked `wants` and `cooldown_left`.
func restore(need: StringName, action: StringName, second: int) -> Dictionary:
	var before := level(need)
	var from_state := state_of(need)
	levels[need] = HllHouseholdTuning.quantize(
		minf(before + _tuning.need_restore.get(action, 0.0), 1.0)
	)
	last_action[action] = second
	return {
		"need": need,
		"before": before,
		"after": levels[need],
		"from_state": from_state,
		"to_state": state_of(need),
	}


## Starts a nap. The baby cannot act until it ends.
func start_nap(second: int) -> void:
	napping_until = second + _tuning.nap_seconds


## The need with the lowest level; the first in order on a tie.
func lowest_need() -> StringName:
	var worst: StringName = HllHouseholdTuning.NEEDS[0]
	for need in HllHouseholdTuning.NEEDS:
		if level(need) < level(worst):
			worst = need
	return worst


func low_needs() -> Array[StringName]:
	var out: Array[StringName] = []
	for need in HllHouseholdTuning.NEEDS:
		if state_of(need) == STATE_LOW:
			out.append(need)
	return out


## Decides whether the baby cries this second. `roll` is a number in [0, 1) from the
## household's seeded roll, so the answer depends only on the inputs.
func cry_now(roll: float, second: int) -> bool:
	var low := low_needs()
	if low.is_empty() or cries_today >= _tuning.cries_per_day_max:
		return false
	if second - last_cry_second < _tuning.cry_cooldown_seconds:
		return false
	if second < napping_until:
		return false
	var chance: float = _tuning.cry_chance_per_second * float(low.size())
	if state_of(HllHouseholdTuning.NEED_COMFORT) == STATE_GOOD:
		chance *= _tuning.comforted_cry_mult
	if roll >= chance:
		return false
	cries_today += 1
	last_cry_second = second
	return true


## Change to the baby's maximum hp in the night's battle.
func hp_delta() -> int:
	var delta := 0
	if state_of(HllHouseholdTuning.NEED_HUNGER) == STATE_GOOD:
		delta += _tuning.fed_hp_bonus
	elif state_of(HllHouseholdTuning.NEED_HUNGER) == STATE_LOW:
		delta -= _tuning.hungry_hp_penalty
	return delta


## How loud the baby's movements are at night, 1.0 being ordinary.
func noise_mult() -> float:
	match state_of(HllHouseholdTuning.NEED_REST):
		STATE_GOOD:
			return _tuning.rested_noise_mult
		STATE_LOW:
			return _tuning.tired_noise_mult
	return 1.0


## What the player sees for each need: level, state, label, the consequence and a hint.
func report() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for need in HllHouseholdTuning.NEEDS:
		var text: Dictionary = _tuning.need_text.get(need, {})
		var current := state_of(need)
		var label_key := "low_label" if current == STATE_LOW else "good_label"
		var effect_key := "low_effect" if current == STATE_LOW else "good_effect"
		var shown_label: String = text.get(label_key, "") if current != STATE_OK else ""
		var shown_effect: String = text.get(effect_key, "") if current != STATE_OK else ""
		(
			out
			. append(
				{
					"need": need,
					"level": level(need),
					"state": current,
					"label": shown_label,
					"effect": shown_effect,
					"hint": text.get("hint", "") if current != STATE_GOOD else "",
					"adverse": current == STATE_LOW,
				}
			)
		)
	return out


func to_dict() -> Dictionary:
	var saved_levels: Dictionary = {}
	for need in levels:
		saved_levels[String(need)] = levels[need]
	var saved_actions: Dictionary = {}
	for action in last_action:
		saved_actions[String(action)] = last_action[action]
	return {
		"levels": saved_levels,
		"last_action": saved_actions,
		"cries_today": cries_today,
		"last_cry_second": last_cry_second,
		"napping_until": napping_until,
	}


static func schema() -> Dictionary:
	var number := {"type": "number", "min": 0.0, "max": 1.0}
	return {
		"type": "dict",
		"strict": true,
		"required": ["levels", "last_action", "cries_today", "last_cry_second", "napping_until"],
		"fields":
		{
			"levels":
			{
				"type": "dict",
				"strict": true,
				"required": ["hunger", "rest", "comfort"],
				"fields": {"hunger": number, "rest": number, "comfort": number},
			},
			"last_action":
			{
				"type": "dict",
				"max": 8,
				"key_max": 32,
				"values": {"type": "int", "min": 0, "max": 1000000},
			},
			"cries_today": {"type": "int", "min": 0, "max": 1000},
			"last_cry_second": {"type": "int", "min": -1000000, "max": 1000000},
			"napping_until": {"type": "int", "min": 0, "max": 1000000},
		},
	}


## Replaces the state from saved data. Returns "" or the problem; nothing changes on a problem.
func restore_dict(data: Dictionary) -> String:
	var problem := HllSchema.validate(data, schema())
	if not problem.is_empty():
		return problem
	var loaded: Dictionary[StringName, float] = {}
	for need in HllHouseholdTuning.NEEDS:
		loaded[need] = HllHouseholdTuning.quantize(
			clampf(float(data["levels"][String(need)]), 0.0, 1.0)
		)
	levels = loaded
	last_action.clear()
	for action: String in data["last_action"]:
		last_action[StringName(action)] = int(data["last_action"][action])
	cries_today = int(data["cries_today"])
	last_cry_second = int(data["last_cry_second"])
	napping_until = int(data["napping_until"])
	return ""
