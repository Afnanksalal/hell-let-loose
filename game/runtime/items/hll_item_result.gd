class_name HllItemResult
extends RefCounted
## The answer to one item request: a craft, a crate, a drop, a discard or a purchase. A
## refusal changes nothing and says why. A dud craft is not a refusal: it is a valid try
## that made nothing, and it is remembered.

enum Status {
	OK,
	DUPLICATE,
	INVALID,
	UNKNOWN_VERB,
	UNKNOWN_INGREDIENT,
	UNKNOWN_ITEM,
	UNKNOWN_COSMETIC,
	LOCKED,
	MISSING,
	INSUFFICIENT,
	FULL,
	ALREADY_OWNED,
	WRONG_PHASE,
	RATE_LIMITED,
	NOT_OWNER,
}

enum Outcome { NONE, CRAFTED, DUD, GRANTED, BOUGHT, DISCARDED, EQUIPPED, UNEQUIPPED }

var status: Status = Status.OK
var outcome: Outcome = Outcome.NONE
var message: String = ""
## The funny line to show: a dud's message, a hint, or a recipe's discovery line.
var text: String = ""
## A nudge toward a recipe, when a run of duds earned one.
var hint: String = ""
var recipe_id: StringName = &""
var new_recipe: bool = false
## Items that were made or removed by this request.
var items: Array[HllGeneratedItem] = []
## Ingredient id -> amount added (for a grant) or used (for a craft).
var ingredients: Dictionary = {}
## Items a grant could not store because the section was full.
var overflow: int = 0
var duplicate: bool = false


func ok() -> bool:
	return status == Status.OK


static func refuse(p_status: Status, p_message: String) -> HllItemResult:
	var result := HllItemResult.new()
	result.status = p_status
	result.message = p_message
	return result


## The verdict stored for a request id and returned again on a retry.
func to_verdict() -> Dictionary:
	var uids: Array[String] = []
	for item in items:
		uids.append(item.uid)
	return {
		"ok": ok(),
		"status": int(status),
		"outcome": int(outcome),
		"reason": message,
		"kind": "items",
		"text": text,
		"recipe": String(recipe_id),
		"items": uids,
	}
