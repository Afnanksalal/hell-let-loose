class_name HllHouseItems
extends RefCounted
## The household's things, owned by one HllItemLedger (D051). Nothing else changes where
## a household item is: not the engine, not the scene, not a quality flag. This class only
## declares the kinds, the spots and the starting layout, and answers questions about them.

const ACTOR_PREFIX: String = "crib_"
const FLASHLIGHT: StringName = &"flashlight"
const COOKIE: StringName = &"cookie"
const BOTTLE: StringName = &"bottle"
const BLANKET: StringName = &"blanket"
const TOY: StringName = &"toy"
const VASE: StringName = &"vase"
## What a baby may carry from the household: two things, three with the `carry_extra`
## upgrade (HllCampaignProgress.has_function). The ledger holds one more than the most a
## baby may carry, so that the night's battle bottle (see HllBattleItems) always has a free
## hand.
const HOLD_LIMIT: int = 2
const EXTRA_HOLD: int = 1
const CARRY_FUNCTION: StringName = &"carry_extra"
const HAND_SLOTS: int = HOLD_LIMIT + EXTRA_HOLD + 1
const COOKIES_IN_JAR: int = 3
const TOYS_IN_CHEST: int = 2

const SPOT_SHELF: StringName = &"nursery_shelf"
const SPOT_FLOOR: StringName = &"nursery_floor"
const SPOT_CHEST: StringName = &"toy_chest"
const SPOT_JAR: StringName = &"cookie_jar"
const SPOT_HIGH_CHAIR: StringName = &"high_chair"
const SPOT_VASE_STAND: StringName = &"vase_stand"
const SPOT_BEDROOM: StringName = &"parent_bedroom"
const SPOT_STASH: StringName = &"baby_stash"

## spot -> the room it is in.
const SPOT_ROOMS: Dictionary = {
	&"nursery_shelf": &"nursery",
	&"nursery_floor": &"nursery",
	&"toy_chest": &"nursery",
	&"cookie_jar": &"kitchen",
	&"high_chair": &"kitchen",
	&"vase_stand": &"hall",
	&"parent_bedroom": &"bedroom",
	&"baby_stash": &"hall",
}
## Items the parent notices when they are gone from their home spot: item kind -> home spot.
const NOTICED_KINDS: Dictionary = {&"flashlight": &"nursery_shelf", &"cookie": &"cookie_jar"}


static func crib_spot(baby: StringName) -> StringName:
	return StringName(ACTOR_PREFIX + String(baby))


static func blanket_of(baby: StringName) -> StringName:
	return StringName("blanket_" + String(baby))


## How many household things `actor` holds. The battle bottle is not one of them.
static func carried(ledger: HllItemLedger, actor: StringName) -> int:
	var count := 0
	for item in ledger.held_by(actor):
		if ledger.kind_of(item) != HllBattleItems.KIND:
			count += 1
	return count


## True when `spot` is one a baby may put something down at: the nursery floor, the
## baby's own crib or the shared stash. Anything else is refused before the ledger runs.
static func is_drop_spot(spot: StringName, baby: StringName) -> bool:
	return spot == SPOT_FLOOR or spot == SPOT_STASH or spot == crib_spot(baby)


static func home_spot(item_kind: StringName) -> StringName:
	return NOTICED_KINDS.get(item_kind, &"")


## Builds the ledger for a set of babies, with the starting layout.
## Returns {ledger, problem}; `problem` is empty on success.
static func build(babies: Array[StringName]) -> Dictionary:
	var ledger := HllItemLedger.new()
	var problem := _declare(ledger, babies)
	if problem.is_empty():
		problem = _stock(ledger, babies)
	return {"ledger": ledger, "problem": problem}


static func _declare(ledger: HllItemLedger, babies: Array[StringName]) -> String:
	var battle_problem := HllBattleItems.define(ledger)
	if not battle_problem.is_empty():
		return battle_problem
	for kind in _kinds():
		var problem := ledger.define_kind(kind)
		if not problem.is_empty():
			return problem
	for spot: StringName in SPOT_ROOMS:
		var problem := ledger.add_spot(spot, HllItemLedger.UNLIMITED)
		if not problem.is_empty():
			return problem
	for baby in babies:
		var problem := ledger.add_spot(crib_spot(baby), 2)
		if problem.is_empty():
			problem = ledger.add_actor(baby, HAND_SLOTS)
		if not problem.is_empty():
			return problem
	return ""


static func _stock(ledger: HllItemLedger, babies: Array[StringName]) -> String:
	var layout: Array[Array] = [
		[FLASHLIGHT, FLASHLIGHT, SPOT_SHELF],
		[BOTTLE, BOTTLE, SPOT_HIGH_CHAIR],
		[VASE, VASE, SPOT_VASE_STAND],
	]
	for n in range(1, COOKIES_IN_JAR + 1):
		layout.append([StringName("cookie_%d" % n), COOKIE, SPOT_JAR])
	for n in range(1, TOYS_IN_CHEST + 1):
		layout.append([StringName("toy_%d" % n), TOY, SPOT_CHEST])
	for baby in babies:
		layout.append([blanket_of(baby), BLANKET, SPOT_FLOOR])
	for row in layout:
		var problem := ledger.add_item(row[0], row[1], row[2])
		if not problem.is_empty():
			return problem
	return ""


static func _kinds() -> Array[HllItemLedger.Kind]:
	var out: Array[HllItemLedger.Kind] = []
	out.append(_kind(FLASHLIGHT, true, false, false, 70.0))
	out.append(_kind(COOKIE, true, true, false, 70.0))
	out.append(_kind(BOTTLE, false, false, true, 80.0))
	out.append(_kind(BLANKET, true, false, false, 70.0))
	out.append(_kind(TOY, true, true, false, 70.0))
	out.append(_kind(VASE, false, true, true, 80.0))
	return out


static func _kind(
	id: StringName, pickable: bool, consumable: bool, in_world: bool, reach: float
) -> HllItemLedger.Kind:
	var kind := HllItemLedger.Kind.new()
	kind.id = id
	kind.pickable = pickable
	kind.consumable = consumable
	kind.usable_in_world = in_world
	kind.reach = reach
	return kind


## Items of the noticed kinds that are not at their home spot: item -> home room.
static func missing(ledger: HllItemLedger) -> Dictionary:
	var out: Dictionary = {}
	for item in ledger.item_ids():
		var home := home_spot(ledger.kind_of(item))
		if home != &"" and ledger.spot_of(item) != home:
			out[item] = SPOT_ROOMS[home]
	return out
