class_name HllProgressResult
extends RefCounted
## The answer to one reward or upgrade request. A refusal changes nothing and says why.

enum Status {
	OK,
	DUPLICATE,
	INVALID,
	UNKNOWN_MISSION,
	UNKNOWN_OUTCOME,
	UNKNOWN_UPGRADE,
	UNKNOWN_COSMETIC,
	UNKNOWN_RESOURCE,
	ALREADY_OWNED,
	MISSING_REQUIREMENT,
	INSUFFICIENT,
	LEDGER_FULL,
	WRONG_PHASE,
	RATE_LIMITED,
	NOT_OWNER,
}

var status: Status = Status.OK
var message: String = ""
var reward_id: String = ""
## Resource -> amount that was added to the owner's balance.
var granted: Dictionary = {}
## Resource -> amount that did not fit under the cap. Reported, never silent.
var clipped: Dictionary = {}
## One personal notice per actor for resources the host does not own. Each is
## {"reward_id": String, "actor": String, "grants": {resource: amount}}.
var notices: Array[Dictionary] = []
## True when this is the stored answer to a request id that was already handled.
var duplicate: bool = false


func ok() -> bool:
	return status == Status.OK


static func refuse(
	p_status: Status, p_message: String, p_reward_id: String = ""
) -> HllProgressResult:
	var result := HllProgressResult.new()
	result.status = p_status
	result.message = p_message
	result.reward_id = p_reward_id
	return result


## The verdict that is stored for a request id and returned again on a retry.
func to_verdict() -> Dictionary:
	return {
		"ok": ok(),
		"status": int(status),
		"reason": message,
		"kind": "progress",
		"reward_id": reward_id,
	}
