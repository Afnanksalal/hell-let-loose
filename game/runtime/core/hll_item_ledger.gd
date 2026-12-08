class_name HllItemLedger
extends HllItemStore
## Who or what holds every item, and the only way an item changes hands. Where the items
## are, and reading and saving that, is HllItemStore's.
##
## Each item is in exactly one place: a world spot, an actor's hands, or gone (used
## up). Every operation checks everything first and then changes one place, so an
## item is never in two places and never lost, however requests arrive. Two actors
## that go for the same item are served in arrival order; the second is told it is
## no longer available.
##
## Operations are inspect, pick up, use, put down and give. Each takes a request id.
## Repeating a request id returns the first answer again with `duplicate` set and
## does nothing, so a retry cannot pick up, use or drop twice. The caller (the host)
## supplies the facts it measured itself: the actor, the distance to the item and the
## current phase. A client's payload only ever names the verb, the item and a spot, see
## `apply_request`.
##
## Effects of using an item are returned as data in the storylet effect format; the
## caller applies them once, when `duplicate` is false.

enum Code {
	OK,
	INVALID,
	UNKNOWN_ACTOR,
	UNKNOWN_ITEM,
	UNKNOWN_SPOT,
	TOO_FAR,
	NOT_AVAILABLE,
	NOT_HELD,
	NOT_ALLOWED,
	FULL,
}

const VERB_INSPECT: StringName = &"inspect"
const VERB_PICK_UP: StringName = &"pick_up"
const VERB_USE: StringName = &"use"
const VERB_PUT_DOWN: StringName = &"put_down"
const VERB_GIVE: StringName = &"give"
const VERBS: Array[StringName] = [VERB_INSPECT, VERB_PICK_UP, VERB_USE, VERB_PUT_DOWN, VERB_GIVE]
const REQUEST_FIELDS: Array[String] = ["id", "verb", "item", "spot", "to"]
const MAX_REQUEST_ID_LENGTH: int = 64
## Answers remembered per actor for repeated request ids.
const RECENT_LIMIT: int = 64


## The answer to one operation.
class Result:
	extends RefCounted
	var code: HllItemLedger.Code = HllItemLedger.Code.OK
	var reason: String = ""
	## True when this is the stored answer to a request id that was already handled.
	var duplicate: bool = false
	var item: StringName = &""
	## Effects of a use. Apply them only when `duplicate` is false.
	var effects: Array[Dictionary] = []
	## Localization key for an inspect.
	var text_key: String = ""

	func ok() -> bool:
		return code == HllItemLedger.Code.OK


# --- operations -------------------------------------------------------------------


func inspect(
	actor: StringName, item: StringName, distance: float, request_id: StringName
) -> Result:
	return _run(actor, request_id, VERB_INSPECT, item, &"", &"", distance, Phase.Id.DAY)


func pick_up(
	actor: StringName, item: StringName, distance: float, request_id: StringName
) -> Result:
	return _run(actor, request_id, VERB_PICK_UP, item, &"", &"", distance, Phase.Id.DAY)


func use(
	actor: StringName, item: StringName, distance: float, phase: Phase.Id, request_id: StringName
) -> Result:
	return _run(actor, request_id, VERB_USE, item, &"", &"", distance, phase)


func put_down(
	actor: StringName, item: StringName, spot: StringName, request_id: StringName
) -> Result:
	return _run(actor, request_id, VERB_PUT_DOWN, item, spot, &"", 0.0, Phase.Id.DAY)


func give(
	actor: StringName,
	item: StringName,
	to_actor: StringName,
	distance: float,
	request_id: StringName
) -> Result:
	return _run(actor, request_id, VERB_GIVE, item, &"", to_actor, distance, Phase.Id.DAY)


## Handles a request from a client. `actor`, `distance` and `phase` come from the host;
## `payload` is untrusted: {"id": String, "verb": String, "item": String, "spot": String,
## "to": String}. Anything malformed is refused without changing state.
func apply_request(actor: StringName, distance: float, phase: Phase.Id, payload: Variant) -> Result:
	var request := _parse_request(payload)
	if request.has("error"):
		return _refuse(Code.INVALID, String(request["error"]))
	return _run(
		actor,
		request["id"],
		request["verb"],
		request["item"],
		request["spot"],
		request["to"],
		distance,
		phase
	)


# --- internals --------------------------------------------------------------------


## The parts of a client request as ids, or {"error": why it is malformed}.
func _parse_request(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return {"error": "request is not a dictionary"}
	var data: Dictionary = payload
	for key: Variant in data:
		if not key is String or not REQUEST_FIELDS.has(key):
			return {"error": "unexpected field"}
	var request_id: Variant = data.get("id")
	var verb: Variant = data.get("verb")
	var error := ""
	if not request_id is String or (request_id as String).is_empty():
		error = "request id is missing"
	elif (request_id as String).length() > MAX_REQUEST_ID_LENGTH:
		error = "request id is too long"
	elif not verb is String or not VERBS.has(StringName(verb as String)):
		error = "unknown verb"
	if not error.is_empty():
		return {"error": error}
	var out: Dictionary = {
		"id": StringName(request_id as String), "verb": StringName(verb as String)
	}
	for field: String in ["item", "spot", "to"]:
		var raw: Variant = data.get(field, "")
		if not raw is String or ((raw as String) != "" and not _valid_id(raw as String)):
			return {"error": "%s is not a valid id" % field}
		out[field] = StringName(raw as String)
	return out


func _run(
	actor: StringName,
	request_id: StringName,
	verb: StringName,
	item: StringName,
	spot: StringName,
	to_actor: StringName,
	distance: float,
	phase: Phase.Id
) -> Result:
	if not _actors.has(actor):
		return _refuse(Code.UNKNOWN_ACTOR, "unknown actor")
	if request_id == &"" or String(request_id).length() > MAX_REQUEST_ID_LENGTH:
		return _refuse(Code.INVALID, "request id is missing or too long")
	var seen: Dictionary = _recent.get(actor, {})
	if seen.has(request_id):
		return _replay(seen[request_id] as Result)
	var result := _execute(actor, verb, item, spot, to_actor, distance, phase)
	result.item = item
	_remember(actor, request_id, result)
	return result


func _execute(
	actor: StringName,
	verb: StringName,
	item: StringName,
	spot: StringName,
	to_actor: StringName,
	distance: float,
	phase: Phase.Id
) -> Result:
	if not _items.has(item):
		return _refuse(Code.UNKNOWN_ITEM, "unknown item")
	if not VERBS.has(verb):
		return _refuse(Code.INVALID, "unknown verb")
	var kind: Kind = _kinds[_items[item]["kind"]]
	var operation := {
		"actor": actor,
		"item": item,
		"kind": kind,
		"spot": spot,
		"to": to_actor,
		"distance": distance,
		"phase": phase,
	}
	# Every verb in VERBS has a `_do_<verb>` taking the operation.
	var result: Result = Callable(self, "_do_%s" % verb).call(operation)
	return result


func _do_inspect(op: Dictionary) -> Result:
	var actor: StringName = op["actor"]
	var item: StringName = op["item"]
	var kind: Kind = op["kind"]
	var distance: float = op["distance"]
	var holder := _holder_of(item)
	if is_gone(item):
		return _refuse(Code.NOT_AVAILABLE, "it is gone")
	if holder != &"" and holder != actor:
		return _refuse(Code.NOT_AVAILABLE, "someone else has it")
	if holder != actor and not _in_reach(kind, distance):
		return _refuse(Code.TOO_FAR, "too far away")
	var inspected := Result.new()
	inspected.text_key = "item.%s.inspect" % kind.id
	return inspected


func _do_pick_up(op: Dictionary) -> Result:
	var actor: StringName = op["actor"]
	var item: StringName = op["item"]
	var kind: Kind = op["kind"]
	var distance: float = op["distance"]
	if is_gone(item) or _holder_of(item) != &"":
		return _refuse(Code.NOT_AVAILABLE, "someone has it or it is gone")
	if not kind.pickable:
		return _refuse(Code.NOT_ALLOWED, "it cannot be picked up")
	if not _in_reach(kind, distance):
		return _refuse(Code.TOO_FAR, "too far away")
	if held_by(actor).size() >= int(_actors[actor]):
		return _refuse(Code.FULL, "hands are full")
	_items[item]["place"] = HELD_PREFIX + String(actor)
	return Result.new()


func _do_use(op: Dictionary) -> Result:
	var item: StringName = op["item"]
	var kind: Kind = op["kind"]
	var refusal := _use_refusal(op["actor"], item, kind, op["distance"], op["phase"])
	if refusal != null:
		return refusal
	var used := Result.new()
	used.effects = kind.use_effects.duplicate(true)
	if kind.consumable:
		_items[item]["place"] = GONE
	return used


## Why `actor` cannot use `item` now, or null when it can.
func _use_refusal(
	actor: StringName, item: StringName, kind: Kind, distance: float, phase: Phase.Id
) -> Result:
	var holder := _holder_of(item)
	if is_gone(item):
		return _refuse(Code.NOT_AVAILABLE, "it is gone")
	if holder != actor and (holder != &"" or not kind.usable_in_world):
		return _refuse(Code.NOT_HELD, "not held")
	if holder != actor and not _in_reach(kind, distance):
		return _refuse(Code.TOO_FAR, "too far away")
	if not kind.usable_phases.is_empty() and not kind.usable_phases.has(phase):
		return _refuse(Code.NOT_ALLOWED, "cannot be used in this phase")
	return null


func _do_put_down(op: Dictionary) -> Result:
	var actor: StringName = op["actor"]
	var item: StringName = op["item"]
	var spot: StringName = op["spot"]
	if _holder_of(item) != actor:
		return _refuse(Code.NOT_HELD, "not held")
	if not _spots.has(spot):
		return _refuse(Code.UNKNOWN_SPOT, "unknown spot")
	if not _spot_has_room(spot):
		return _refuse(Code.FULL, "no room there")
	_items[item]["place"] = WORLD_PREFIX + String(spot)
	return Result.new()


func _do_give(op: Dictionary) -> Result:
	var actor: StringName = op["actor"]
	var item: StringName = op["item"]
	var to_actor: StringName = op["to"]
	if _holder_of(item) != actor:
		return _refuse(Code.NOT_HELD, "not held")
	if not _actors.has(to_actor) or to_actor == actor:
		return _refuse(Code.UNKNOWN_ACTOR, "cannot give to that actor")
	if not _in_reach(op["kind"], op["distance"]):
		return _refuse(Code.TOO_FAR, "too far away")
	if held_by(to_actor).size() >= int(_actors[to_actor]):
		return _refuse(Code.FULL, "their hands are full")
	_items[item]["place"] = HELD_PREFIX + String(to_actor)
	return Result.new()


func _in_reach(kind: Kind, distance: float) -> bool:
	return is_finite(distance) and distance >= 0.0 and distance <= kind.reach


func _remember(actor: StringName, request_id: StringName, result: Result) -> void:
	if not _recent.has(actor):
		_recent[actor] = {}
		_order[actor] = []
	(_recent[actor] as Dictionary)[request_id] = result
	var order: Array = _order[actor]
	order.append(request_id)
	if order.size() > RECENT_LIMIT:
		(_recent[actor] as Dictionary).erase(order.pop_front())


func _replay(first: Result) -> Result:
	var again := Result.new()
	again.code = first.code
	again.reason = first.reason
	again.item = first.item
	again.effects = first.effects.duplicate(true)
	again.text_key = first.text_key
	again.duplicate = true
	return again


func _refuse(code: Code, reason: String) -> Result:
	var result := Result.new()
	result.code = code
	result.reason = reason
	return result
