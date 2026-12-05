class_name HllSocialResult
extends RefCounted
## The answer to one social request or report. A refusal changes nothing and says why. `line`
## is the funny feedback the player sees, `reason` the plain cause, `data` what happened.

enum Status {
	OK,
	DUPLICATE,
	INVALID,
	UNKNOWN,
	NOT_ALLOWED,
	TOO_SOON,
	EMPTY,
	LIMIT,
	LOCKED,
	INSUFFICIENT,
	WRONG_PHASE,
	RATE_LIMITED,
	NOT_OWNER,
	FADED,
	NOTHING_TO_DO,
}

var status: Status = Status.OK
var reason: String = ""
var line: String = ""
var data: Dictionary = {}
## True when this is the stored answer to a request id that was already handled.
var duplicate: bool = false


func ok() -> bool:
	return status == Status.OK


static func success(p_data: Dictionary = {}) -> HllSocialResult:
	var result := HllSocialResult.new()
	result.data = p_data
	return result


static func refuse(p_status: Status, p_reason: String) -> HllSocialResult:
	var result := HllSocialResult.new()
	result.status = p_status
	result.reason = p_reason
	return result


## The verdict that is stored for a request id and returned again on a retry.
func to_verdict() -> Dictionary:
	return {
		"ok": ok(),
		"status": int(status),
		"reason": reason,
		"line": line,
		"kind": "social",
		"data": data.duplicate(true),
	}


## The result a stored verdict stands for.
static func from_verdict(stored: Dictionary) -> HllSocialResult:
	var result := HllSocialResult.new()
	if not stored.has("status"):
		result.status = Status.INVALID
		result.reason = String(stored.get("reason", "stale request id"))
		return result
	result.status = int(stored["status"]) as Status
	result.reason = String(stored.get("reason", ""))
	result.line = String(stored.get("line", ""))
	var kept: Variant = stored.get("data", {})
	result.data = (kept as Dictionary).duplicate(true) if kept is Dictionary else {}
	result.duplicate = true
	return result
