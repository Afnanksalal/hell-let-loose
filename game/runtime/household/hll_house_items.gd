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
## The single-baby scene's actor and request id for its ledger.
const SCENE_BABY: StringName = &"scene_baby"
const SCENE_REQUEST: StringName = &"scene_request"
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
			problem = ledger.add_actor(baby, 2)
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


# --- the single-baby scene's quality flags -----------------------------------------------


## Applies one interaction of the single-baby scene (flashlight, vase, dog, cookie jar) to
## the campaign facts, through an item ledger. The facts are rebuilt as a ledger, the
## ledger decides what is possible and moves the items, and the result is written back.
## Returns {ok, line, mischief, alarm, rush}, the shape the scene reads. Suspicion belongs
## to the caller (see HllHouseholdRules).
static func interact(kind: StringName, state: CampaignState) -> Dictionary:
	var result: Dictionary = {
		"ok": false, "line": "", "mischief": false, "alarm": false, "rush": false
	}
	var ledger := _ledger_from_facts(state)
	match kind:
		&"flashlight":
			if ledger.holder_of(FLASHLIGHT) == SCENE_BABY:
				result["line"] = "You already have the flashlight."
			elif ledger.pick_up(SCENE_BABY, FLASHLIGHT, 0.0, SCENE_REQUEST).ok():
				state.set_q(&"has_flashlight", true)
				result.merge(
					{"ok": true, "mischief": true, "line": "FLASHLIGHT! Spooky time."}, true
				)
		&"vase":
			if ledger.is_gone(VASE):
				result["line"] = "It is already in a hundred pieces."
			elif ledger.use(SCENE_BABY, VASE, 0.0, Phase.Id.DAY, SCENE_REQUEST).ok():
				state.set_q(&"vase_broken", true)
				result.merge({"ok": true, "mischief": true, "alarm": true, "line": "CRASH!"}, true)
		&"dog":
			if state.has_flag(&"dog_friend"):
				result["line"] = "The dog licks your whole face."
			elif ledger.holder_of(&"pocket_cookie") == SCENE_BABY:
				if ledger.use(SCENE_BABY, &"pocket_cookie", 0.0, Phase.Id.DAY, SCENE_REQUEST).ok():
					state.set_q(&"dog_friend", true)
					state.set_q(HllHouseholdRules.Q_COOKIE_POCKET, false)
					result.merge({"ok": true, "line": "Best friends forever."}, true)
			else:
				result["line"] = "The dog stares at your empty hands."
		&"cookie_jar":
			var picked := ledger.pick_up(SCENE_BABY, &"jar_cookie_a", 0.0, &"scene_pick_a")
			var ate := ledger.use(SCENE_BABY, &"jar_cookie_a", 0.0, Phase.Id.DAY, &"scene_eat")
			if picked.ok() and ate.ok():
				state.set_q(&"cookies_eaten", int(state.get_q(&"cookies_eaten", 0)) + 1)
				state.set_q(HllHouseholdRules.Q_COOKIE_POCKET, true)
				result.merge(
					{"ok": true, "mischief": true, "rush": true, "line": "NOM! Sugar rush!"}, true
				)
	return result


## The ledger the scene's facts describe: the flashlight on its shelf or in hand, the vase
## standing or gone, a cookie in the pocket when the flag says so, and two cookies in the
## jar (the scene's jar never runs dry, so every call starts with fresh ones).
static func _ledger_from_facts(state: CampaignState) -> HllItemLedger:
	var ledger := HllItemLedger.new()
	for item_kind in _kinds():
		ledger.define_kind(item_kind)
	for spot: StringName in SPOT_ROOMS:
		ledger.add_spot(spot, HllItemLedger.UNLIMITED)
	ledger.add_actor(SCENE_BABY, 8)
	var held: String = HllItemLedger.HELD_PREFIX + String(SCENE_BABY)
	var at_jar: String = HllItemLedger.WORLD_PREFIX + String(SPOT_JAR)
	var shelf: String = HllItemLedger.WORLD_PREFIX + String(SPOT_SHELF)
	var stand: String = HllItemLedger.WORLD_PREFIX + String(SPOT_VASE_STAND)
	var items: Dictionary = {
		String(FLASHLIGHT):
		{"kind": String(FLASHLIGHT), "place": held if state.has_flag(&"has_flashlight") else shelf},
		String(VASE):
		{
			"kind": String(VASE),
			"place": HllItemLedger.GONE if state.has_flag(&"vase_broken") else stand
		},
		"jar_cookie_a": {"kind": String(COOKIE), "place": at_jar},
	}
	if state.has_flag(HllHouseholdRules.Q_COOKIE_POCKET):
		items["pocket_cookie"] = {"kind": String(COOKIE), "place": held}
	var problem := ledger.restore({"items": items})
	assert(problem.is_empty(), problem)
	return ledger
