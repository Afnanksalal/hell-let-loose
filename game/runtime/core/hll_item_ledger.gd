class_name HllItemLedger
extends RefCounted
## Who or what holds every item, and the only way an item changes hands.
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

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const GONE: String = "gone"
const WORLD_PREFIX: String = "world:"
const HELD_PREFIX: String = "held:"
const UNLIMITED: int = -1
const DEFAULT_CAPACITY: int = 2
const MAX_ITEMS: int = 512
const MAX_ACTORS: int = 32
const MAX_SPOTS: int = 256
const MAX_REQUEST_ID_LENGTH: int = 64
## Answers remembered per actor for repeated request ids.
const RECENT_LIMIT: int = 64

## kind -> Kind
var _kinds: Dictionary = {}
## item id -> {"kind": StringName, "place": String}
var _items: Dictionary = {}
## actor id -> capacity
var _actors: Dictionary = {}
## spot id -> capacity
var _spots: Dictionary = {}
## actor id -> {request id -> Result}, oldest first through _order
var _recent: Dictionary = {}
var _order: Dictionary = {}
var _id_pattern: RegEx


## What an item kind allows.
class Kind:
	extends RefCounted
	var id: StringName = &""
	var pickable: bool = true
	## Using it uses it up.
	var consumable: bool = false
	## It can be used without being held, where it lies.
	var usable_in_world: bool = false
	## Phases it can be used in. Empty means any.
	var usable_phases: Array[Phase.Id] = []
	## Furthest distance an actor may act on it from.
	var reach: float = 60.0
	## Storylet-format effects returned when it is used.
	var use_effects: Array[Dictionary] = []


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


func _init() -> void:
	_id_pattern = RegEx.create_from_string(ID_PATTERN)


# --- setup ------------------------------------------------------------------------


## Declares an item kind. Returns "" or the problem.
func define_kind(kind: Kind) -> String:
	if not _valid_id(String(kind.id)):
		return "kind id is not lower snake case"
	if _kinds.has(kind.id):
		return "kind already defined"
	if kind.reach < 0.0 or not is_finite(kind.reach):
		return "reach must be a finite number of at least 0"
	_kinds[kind.id] = kind
	return ""


func add_spot(spot: StringName, capacity: int = UNLIMITED) -> String:
	if not _valid_id(String(spot)):
		return "spot id is not lower snake case"
	if _spots.has(spot):
		return "spot already exists"
	if _spots.size() >= MAX_SPOTS:
		return "too many spots"
	if capacity < 0 and capacity != UNLIMITED:
		return "capacity must be 0 or more, or UNLIMITED"
	_spots[spot] = capacity
	return ""


## Creates an item at a spot. Returns "" or the problem.
func add_item(item: StringName, kind: StringName, spot: StringName) -> String:
	if not _valid_id(String(item)):
		return "item id is not lower snake case"
	if _items.has(item):
		return "item already exists"
	if _items.size() >= MAX_ITEMS:
		return "too many items"
	if not _kinds.has(kind):
		return "unknown kind"
	if not _spots.has(spot):
		return "unknown spot"
	if not _spot_has_room(spot):
		return "spot is full"
	_items[item] = {"kind": kind, "place": WORLD_PREFIX + String(spot)}
	return ""


func add_actor(actor: StringName, capacity: int = DEFAULT_CAPACITY) -> String:
	if not _valid_id(String(actor)):
		return "actor id is not lower snake case"
	if _actors.has(actor):
		return "actor already present"
	if _actors.size() >= MAX_ACTORS:
		return "too many actors"
	if capacity < 0:
		return "capacity must be 0 or more"
	_actors[actor] = capacity
	return ""


## Removes an actor and puts everything they hold down at `spot`, all or nothing.
## Returns "" or the problem; on a problem nothing changes.
func remove_actor(actor: StringName, spot: StringName) -> String:
	if not _actors.has(actor):
		return "unknown actor"
	if not _spots.has(spot):
		return "unknown spot"
	var held := held_by(actor)
	if not _spot_has_room(spot, held.size()):
		return "spot is full"
	for item in held:
		_items[item]["place"] = WORLD_PREFIX + String(spot)
	_actors.erase(actor)
	_recent.erase(actor)
	_order.erase(actor)
	return ""


## Puts items held by actors that are not present (after a load) down at `spot`.
## All or nothing. Returns "" or the problem.
func release_absent(spot: StringName) -> String:
	if not _spots.has(spot):
		return "unknown spot"
	var strays: Array[StringName] = []
	for item in item_ids():
		var holder := _holder_of(item)
		if holder != &"" and not _actors.has(holder):
			strays.append(item)
	if not _spot_has_room(spot, strays.size()):
		return "spot is full"
	for item in strays:
		_items[item]["place"] = WORLD_PREFIX + String(spot)
	return ""


# --- reading ----------------------------------------------------------------------


func has_actor(actor: StringName) -> bool:
	return _actors.has(actor)


func has_item(item: StringName) -> bool:
	return _items.has(item)


## Sorted.
func item_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for item: StringName in _items:
		out.append(item)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func kind_of(item: StringName) -> StringName:
	return _items[item]["kind"] if _items.has(item) else &""


## The spot an item lies at, or &"" when it is held or gone.
func spot_of(item: StringName) -> StringName:
	var place := _place_of(item)
	if place.begins_with(WORLD_PREFIX):
		return StringName(place.trim_prefix(WORLD_PREFIX))
	return &""


## The actor holding an item, or &"".
func holder_of(item: StringName) -> StringName:
	return _holder_of(item)


func is_gone(item: StringName) -> bool:
	return _place_of(item) == GONE


## Items an actor holds, sorted.
func held_by(actor: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for item in item_ids():
		if _holder_of(item) == actor:
			out.append(item)
	return out


## Items lying at a spot, sorted.
func items_at(spot: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for item in item_ids():
		if spot_of(item) == spot:
			out.append(item)
	return out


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
	if not payload is Dictionary:
		return _refuse(Code.INVALID, "request is not a dictionary")
	var data: Dictionary = payload
	for key: Variant in data:
		if not key is String or not ["id", "verb", "item", "spot", "to"].has(key):
			return _refuse(Code.INVALID, "unexpected field")
	var request_id: Variant = data.get("id")
	if not request_id is String or (request_id as String).is_empty():
		return _refuse(Code.INVALID, "request id is missing")
	if (request_id as String).length() > MAX_REQUEST_ID_LENGTH:
		return _refuse(Code.INVALID, "request id is too long")
	var verb: Variant = data.get("verb")
	if not verb is String or not VERBS.has(StringName(verb as String)):
		return _refuse(Code.INVALID, "unknown verb")
	var names: Dictionary = {}
	for field in ["item", "spot", "to"]:
		var raw: Variant = data.get(field, "")
		if not raw is String or ((raw as String) != "" and not _valid_id(raw as String)):
			return _refuse(Code.INVALID, "%s is not a valid id" % field)
		names[field] = StringName(raw as String)
	return _run(
		actor,
		StringName(request_id as String),
		StringName(verb as String),
		names["item"],
		names["spot"],
		names["to"],
		distance,
		phase
	)


# --- saving -----------------------------------------------------------------------


func to_dict() -> Dictionary:
	var items: Dictionary = {}
	for item in item_ids():
		items[String(item)] = {"kind": String(_items[item]["kind"]), "place": _items[item]["place"]}
	return {"items": items}


## Replaces the items with a saved set. Kinds and spots must already be defined; actors
## need not be present. The input is untrusted: nothing changes unless all of it is
## valid and consistent. Returns "" or the problem.
func restore(data: Variant) -> String:
	if not data is Dictionary or not (data as Dictionary).get("items") is Dictionary:
		return "items are missing"
	var saved: Dictionary = (data as Dictionary)["items"]
	if saved.size() > MAX_ITEMS:
		return "too many items"
	var loaded: Dictionary = {}
	var spot_counts: Dictionary = {}
	var held_counts: Dictionary = {}
	for raw_id: Variant in saved:
		if not raw_id is String or not _valid_id(raw_id as String):
			return "an item id is not valid"
		var entry: Variant = saved[raw_id]
		if not entry is Dictionary:
			return "item '%s' is malformed" % raw_id
		var raw_kind: Variant = (entry as Dictionary).get("kind")
		var raw_place: Variant = (entry as Dictionary).get("place")
		if not raw_kind is String or not _kinds.has(StringName(raw_kind as String)):
			return "item '%s' has an unknown kind" % raw_id
		if not raw_place is String:
			return "item '%s' has no place" % raw_id
		var place: String = raw_place
		if place.begins_with(WORLD_PREFIX):
			var spot := StringName(place.trim_prefix(WORLD_PREFIX))
			if not _spots.has(spot):
				return "item '%s' lies at an unknown spot" % raw_id
			spot_counts[spot] = int(spot_counts.get(spot, 0)) + 1
		elif place.begins_with(HELD_PREFIX):
			var holder := place.trim_prefix(HELD_PREFIX)
			if not _valid_id(holder):
				return "item '%s' has a bad holder" % raw_id
			held_counts[holder] = int(held_counts.get(holder, 0)) + 1
		elif place != GONE:
			return "item '%s' has an unknown place" % raw_id
		loaded[StringName(raw_id as String)] = {
			"kind": StringName(raw_kind as String), "place": place
		}
	for spot: StringName in spot_counts:
		var room: int = _spots[spot]
		if room != UNLIMITED and int(spot_counts[spot]) > room:
			return "spot '%s' holds more than it can" % spot
	for holder: String in held_counts:
		var room := int(_actors.get(StringName(holder), DEFAULT_CAPACITY))
		if int(held_counts[holder]) > room:
			return "'%s' holds more than they can" % holder
	_items = loaded
	_recent.clear()
	_order.clear()
	return ""


## Looks for broken invariants. Empty means every item is in exactly one valid place
## and nobody holds or stores more than they can.
func check_invariants() -> Array[String]:
	var problems: Array[String] = []
	var spot_counts: Dictionary = {}
	var held_counts: Dictionary = {}
	for item in item_ids():
		var entry: Dictionary = _items[item]
		if not _kinds.has(entry["kind"]):
			problems.append("%s: unknown kind" % item)
		var place: String = entry["place"]
		if place.begins_with(WORLD_PREFIX):
			var spot := StringName(place.trim_prefix(WORLD_PREFIX))
			if not _spots.has(spot):
				problems.append("%s: unknown spot" % item)
			spot_counts[spot] = int(spot_counts.get(spot, 0)) + 1
		elif place.begins_with(HELD_PREFIX):
			var holder := StringName(place.trim_prefix(HELD_PREFIX))
			held_counts[holder] = int(held_counts.get(holder, 0)) + 1
		elif place != GONE:
			problems.append("%s: unknown place" % item)
	for spot: StringName in spot_counts:
		if _spots.has(spot) and _spots[spot] != UNLIMITED and spot_counts[spot] > _spots[spot]:
			problems.append("spot %s is over capacity" % spot)
	for holder: StringName in held_counts:
		if _actors.has(holder) and held_counts[holder] > _actors[holder]:
			problems.append("%s holds too many items" % holder)
	return problems


# --- internals --------------------------------------------------------------------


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
	var kind: Kind = _kinds[_items[item]["kind"]]
	var holder := _holder_of(item)
	var gone := is_gone(item)
	match verb:
		VERB_INSPECT:
			if gone:
				return _refuse(Code.NOT_AVAILABLE, "it is gone")
			if holder != &"" and holder != actor:
				return _refuse(Code.NOT_AVAILABLE, "someone else has it")
			if holder != actor and not _in_reach(kind, distance):
				return _refuse(Code.TOO_FAR, "too far away")
			var inspected := Result.new()
			inspected.text_key = "item.%s.inspect" % kind.id
			return inspected
		VERB_PICK_UP:
			if gone or holder != &"":
				return _refuse(Code.NOT_AVAILABLE, "someone has it or it is gone")
			if not kind.pickable:
				return _refuse(Code.NOT_ALLOWED, "it cannot be picked up")
			if not _in_reach(kind, distance):
				return _refuse(Code.TOO_FAR, "too far away")
			if held_by(actor).size() >= int(_actors[actor]):
				return _refuse(Code.FULL, "hands are full")
			_items[item]["place"] = HELD_PREFIX + String(actor)
			return Result.new()
		VERB_USE:
			if gone:
				return _refuse(Code.NOT_AVAILABLE, "it is gone")
			if holder != actor:
				if holder != &"" or not kind.usable_in_world:
					return _refuse(Code.NOT_HELD, "not held")
				if not _in_reach(kind, distance):
					return _refuse(Code.TOO_FAR, "too far away")
			if not kind.usable_phases.is_empty() and not kind.usable_phases.has(phase):
				return _refuse(Code.NOT_ALLOWED, "cannot be used in this phase")
			var used := Result.new()
			used.effects = kind.use_effects.duplicate(true)
			if kind.consumable:
				_items[item]["place"] = GONE
			return used
		VERB_PUT_DOWN:
			if holder != actor:
				return _refuse(Code.NOT_HELD, "not held")
			if not _spots.has(spot):
				return _refuse(Code.UNKNOWN_SPOT, "unknown spot")
			if not _spot_has_room(spot):
				return _refuse(Code.FULL, "no room there")
			_items[item]["place"] = WORLD_PREFIX + String(spot)
			return Result.new()
		VERB_GIVE:
			if holder != actor:
				return _refuse(Code.NOT_HELD, "not held")
			if not _actors.has(to_actor) or to_actor == actor:
				return _refuse(Code.UNKNOWN_ACTOR, "cannot give to that actor")
			if not _in_reach(kind, distance):
				return _refuse(Code.TOO_FAR, "too far away")
			if held_by(to_actor).size() >= int(_actors[to_actor]):
				return _refuse(Code.FULL, "their hands are full")
			_items[item]["place"] = HELD_PREFIX + String(to_actor)
			return Result.new()
	return _refuse(Code.INVALID, "unknown verb")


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


func _place_of(item: StringName) -> String:
	return _items[item]["place"] if _items.has(item) else ""


func _holder_of(item: StringName) -> StringName:
	var place := _place_of(item)
	if place.begins_with(HELD_PREFIX):
		return StringName(place.trim_prefix(HELD_PREFIX))
	return &""


func _spot_has_room(spot: StringName, extra: int = 1) -> bool:
	var room: int = _spots[spot]
	return room == UNLIMITED or items_at(spot).size() + extra <= room


func _valid_id(value: String) -> bool:
	return _id_pattern.search(value) != null
