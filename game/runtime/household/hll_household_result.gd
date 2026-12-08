class_name HllHouseholdResult
extends RefCounted
## The answer to one household request or time step. A refusal always has a reason the
## player can read, and changes nothing.

enum Code {
	OK,
	INVALID,
	UNKNOWN_ACTOR,
	WRONG_PHASE,
	BAD_CLOCK,
	TOO_FAR,
	BUSY,
	NOT_NEEDED,
	COOLDOWN,
	NOT_HELD,
	UNAVAILABLE,
	LOCKED,
	NOT_ALLOWED,
}

var code: Code = Code.OK
## A sentence for the player. Empty on success unless the action has something to say.
var reason: String = ""
## True when this is the stored answer to a request id that was already handled.
var duplicate: bool = false
## What happened, in order. Each has a `type`: "suspicion", "need", "noise", "cry",
## "soothed", "power_*", "stage", "check", "dawn_result", "next_day", "phase".
var events: Array[Dictionary] = []


func ok() -> bool:
	return code == Code.OK


static func refuse(p_code: Code, p_reason: String) -> HllHouseholdResult:
	var result := HllHouseholdResult.new()
	result.code = p_code
	result.reason = p_reason
	return result


func copy_as_duplicate() -> HllHouseholdResult:
	var again := HllHouseholdResult.new()
	again.code = code
	again.reason = reason
	again.events = events.duplicate(true)
	again.duplicate = true
	return again


## The events of one type, in order.
func of_type(type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in events:
		if event["type"] == type:
			out.append(event)
	return out
