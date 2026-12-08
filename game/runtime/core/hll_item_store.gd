class_name HllItemStore
extends RefCounted
## Where every item is: the item kinds, the spots, the actors and the place of each item
## (a world spot, an actor's hands, or gone), with the reading, saving and invariant checks
## on them. It moves nothing by itself; HllItemLedger, which extends it, is the only way
## an item changes hands.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const GONE: String = "gone"
const WORLD_PREFIX: String = "world:"
const HELD_PREFIX: String = "held:"
const UNLIMITED: int = -1
const DEFAULT_CAPACITY: int = 2
const MAX_ITEMS: int = 512
const MAX_ACTORS: int = 32
const MAX_SPOTS: int = 256

## kind -> Kind
var _kinds: Dictionary = {}
## item id -> {"kind": StringName, "place": String}
var _items: Dictionary = {}
## actor id -> capacity
var _actors: Dictionary = {}
## spot id -> capacity
var _spots: Dictionary = {}
## actor id -> {request id -> HllItemLedger.Result}, oldest first through _order. The
## ledger fills it; it is dropped here when the actor or the whole item set goes.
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
	var problem := ""
	if not _valid_id(String(item)):
		problem = "item id is not lower snake case"
	elif _items.has(item):
		problem = "item already exists"
	elif _items.size() >= MAX_ITEMS:
		problem = "too many items"
	elif not _kinds.has(kind):
		problem = "unknown kind"
	elif not _spots.has(spot):
		problem = "unknown spot"
	elif not _spot_has_room(spot):
		problem = "spot is full"
	else:
		_items[item] = {"kind": kind, "place": WORLD_PREFIX + String(spot)}
	return problem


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
	var counts: Dictionary = {"spots": {}, "held": {}}
	for raw_id: Variant in saved:
		var problem := _load_entry(raw_id, saved[raw_id], loaded, counts)
		if not problem.is_empty():
			return problem
	var over := _capacity_problem(counts)
	if not over.is_empty():
		return over
	_items = loaded
	_recent.clear()
	_order.clear()
	return ""


## Checks one saved item and adds it to `loaded`, counting where it is. Returns "" or the
## problem.
func _load_entry(raw_id: Variant, entry: Variant, loaded: Dictionary, counts: Dictionary) -> String:
	if not raw_id is String or not _valid_id(raw_id as String):
		return "an item id is not valid"
	if not entry is Dictionary:
		return "item '%s' is malformed" % raw_id
	var raw_kind: Variant = (entry as Dictionary).get("kind")
	var raw_place: Variant = (entry as Dictionary).get("place")
	if not raw_kind is String or not _kinds.has(StringName(raw_kind as String)):
		return "item '%s' has an unknown kind" % raw_id
	if not raw_place is String:
		return "item '%s' has no place" % raw_id
	var problem := _count_place(raw_place as String, counts)
	if not problem.is_empty():
		return "item '%s' %s" % [raw_id, problem]
	loaded[StringName(raw_id as String)] = {
		"kind": StringName(raw_kind as String), "place": raw_place as String
	}
	return ""


## Counts a saved place for the capacity check. Returns "" or what is wrong with it.
func _count_place(place: String, counts: Dictionary) -> String:
	var problem := ""
	if place.begins_with(WORLD_PREFIX):
		var spot := StringName(place.trim_prefix(WORLD_PREFIX))
		if _spots.has(spot):
			counts["spots"][spot] = int(counts["spots"].get(spot, 0)) + 1
		else:
			problem = "lies at an unknown spot"
	elif place.begins_with(HELD_PREFIX):
		var holder := place.trim_prefix(HELD_PREFIX)
		if _valid_id(holder):
			counts["held"][holder] = int(counts["held"].get(holder, 0)) + 1
		else:
			problem = "has a bad holder"
	elif place != GONE:
		problem = "has an unknown place"
	return problem


func _capacity_problem(counts: Dictionary) -> String:
	for spot: StringName in counts["spots"]:
		var room: int = _spots[spot]
		if room != UNLIMITED and int(counts["spots"][spot]) > room:
			return "spot '%s' holds more than it can" % spot
	for holder: String in counts["held"]:
		var room := int(_actors.get(StringName(holder), DEFAULT_CAPACITY))
		if int(counts["held"][holder]) > room:
			return "'%s' holds more than they can" % holder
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
