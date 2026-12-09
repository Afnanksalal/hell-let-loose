class_name HllHouseHost
extends RefCounted
## The host's side of the household (solo is a host with one player). It owns the
## HllHouseholdEngine and everything the engine asks the host to measure: where each baby
## is, which room that is, how far it stands from the thing it uses, whether the parent
## really could have seen it, and how often it was caught.
##
## A client sends a request ({"id", "verb", "kind"?, "at"?, "spot"?, "target"?, "x"?, "y"?})
## and a position. Nothing in it is believed: the position is clamped to what a baby can
## walk since the last report, the room and the distance come from that position and the
## floor plan (HllHouseLayout), the item is found by kind in the ledger, and a claim that
## the parent saw the baby only counts when the household's parent is in that room.
## Every request therefore ends in HllHouseholdEngine.handle, which refuses anything the
## rules do not allow and changes nothing when it does.
##
## Time is the `clock` (msec) the game supplies. A paused game stops it, so a pause never
## counts as household time.

## Fastest a baby can really move: a sugar rush (about 270 px/s) plus slack for frame jitter.
const MAX_SPEED: float = 420.0
## How far a report may differ from the walk allowed since the last one, in pixels.
const POSITION_SLACK: float = 48.0
## Least time between two accepted "the parent saw me" claims for one baby.
const SEEN_GAP_MSEC: int = 2000
const MAX_KIND_LENGTH: int = 32
## Furthest a reported position may be from the house, in pixels.
const MAX_COORDINATE: float = 100000.0
## Where an item kind is found, by the interactable that offers it.
const TAKE_SPOTS: Dictionary = {
	&"flashlight": HllHouseItems.SPOT_SHELF,
	&"cookie": HllHouseItems.SPOT_JAR,
	&"toy": HllHouseItems.SPOT_CHEST,
}
## The names a request may give for a place to put something down.
const DROP_SPOTS: Dictionary = {
	&"floor": HllHouseItems.SPOT_FLOOR,
	&"stash": HllHouseItems.SPOT_STASH,
}
const CRIB_SPOT_NAME: StringName = &"crib"
## What the baby is told after a gesture at the neighbour.
const GESTURE_LINES: Dictionary = {
	HllVisitor.GESTURE_WAVE: "The neighbour beams back.",
	HllVisitor.GESTURE_PRANK: "Gotcha! The neighbour jumps a mile.",
}
const EXPLAIN_LINES: int = 6
const EVENT_LIMIT: int = 12
const TEXT_LIMIT: int = 160
## The interactable keys (see HllHouseLayout) a request may name in `at`.
const REACH_KEYS: Array[StringName] = [
	&"crib",
	&"flashlight",
	&"blanket",
	&"toy_pile",
	&"toy_chest",
	&"vase",
	&"dog",
	&"cookie_jar",
	&"bottle",
]

var engine: HllHouseholdEngine
## The neighbour of the day's plan, or null when the game has none (D243).
var visitor: HllVisitor
## `func() -> int` in msec: the game's household clock.
var clock: Callable = Callable()

var _where: Dictionary[StringName, Vector2] = {}
var _where_at: Dictionary[StringName, int] = {}
var _seen_at: Dictionary[StringName, int] = {}
var _caught: Dictionary[StringName, int] = {}
var _failed: Dictionary[StringName, bool] = {}


func _init(p_clock: Callable = Callable()) -> void:
	clock = p_clock


## A new household of `babies`. Returns "" or the problem.
func setup(seed_value: int, babies: Array[StringName]) -> String:
	engine = HllHouseholdEngine.new()
	var problem := engine.setup(seed_value, HllHouseholdTuning.load_default(), babies)
	if problem.is_empty():
		_reset_bodies()
		engine.rebase_clock(_now())
	return problem


## Replaces the household from a save (the household section and the item ledger of the
## save payload). Returns "" or why it was refused; the household is unchanged then.
func restore(household: Variant, items: Variant) -> String:
	var problem := engine.restore(household, items)
	if problem.is_empty():
		_reset_bodies()
		engine.rebase_clock(_now())
	return problem


func babies() -> Array[StringName]:
	return engine.babies()


# --- time and phases ----------------------------------------------------------------


## Brings the household up to the clock. Returns what happened in the seconds that passed;
## an unusable clock (backwards, or too far ahead) is put right instead of refused.
func tick() -> HllHouseholdResult:
	var result := engine.advance(_now())
	if (
		result.code == HllHouseholdResult.Code.BAD_CLOCK
		or result.code == HllHouseholdResult.Code.INVALID
	):
		engine.rebase_clock(_now())
		return HllHouseholdResult.new()
	return result


## Follows the game into `target` on `day`. Entering the phase the household already is in
## (a new game starts in its first day) changes nothing. Returns the result of the move.
func enter_phase(target: Phase.Id, day: int) -> HllHouseholdResult:
	if engine.phase == target and engine.day == day:
		return HllHouseholdResult.new()
	var result := engine.enter_phase(target, day, _now())
	if result.ok():
		_start_bodies(target)
	return result


## Everything the babies carry stays at home, in the stash, when the night starts, so the
## night's battle bottle is the only thing in their hands. Items the parent keeps track of
## go back to where they belong. Returns the problems met.
func put_down_for_night() -> Array[String]:
	var problems: Array[String] = []
	for baby in engine.babies():
		for item in engine.ledger.held_by(baby):
			var kind := engine.ledger.kind_of(item)
			if kind == HllBattleItems.KIND:
				continue
			var home := HllHouseItems.home_spot(kind)
			var spot := home if home != &"" else HllHouseItems.SPOT_STASH
			var answer := engine.ledger.put_down(baby, item, spot, StringName("night_%s" % item))
			if not answer.ok():
				problems.append("%s: %s" % [item, answer.reason])
	return problems


# --- bodies: where the babies are -------------------------------------------------------


func _reset_bodies() -> void:
	_where.clear()
	_where_at.clear()
	_seen_at.clear()
	_caught.clear()
	_failed.clear()
	for baby in engine.babies():
		place(baby, HllHouseLayout.BABY_START)


func _start_bodies(target: Phase.Id) -> void:
	_seen_at.clear()
	_caught.clear()
	_failed.clear()
	for baby in engine.babies():
		place(
			baby,
			HllHouseLayout.FRONT_DOOR if target == Phase.Id.DAWN else HllHouseLayout.BABY_START
		)


func place(actor: StringName, pos: Vector2) -> void:
	_where[actor] = pos
	_where_at[actor] = _now()
	engine.report_room(actor, HllHouseLayout.room_at(pos))


func position_of(actor: StringName) -> Vector2:
	return _where.get(actor, HllHouseLayout.BABY_START)


func room_of(actor: StringName) -> StringName:
	return HllHouseLayout.room_at(position_of(actor))


## A baby says where it is. The position moves at most as far as a baby can have walked
## since the last report; further than that, the baby is put as far along the line as it
## could have got. Returns the position the host now believes.
func report_position(actor: StringName, claimed: Vector2) -> Vector2:
	if not _where.has(actor) or not is_finite(claimed.x) or not is_finite(claimed.y):
		return position_of(actor)
	var now := _now()
	var seconds := maxf(float(now - int(_where_at[actor])) / 1000.0, 0.0)
	var reach := MAX_SPEED * seconds + POSITION_SLACK
	var from: Vector2 = _where[actor]
	var accepted := from + (claimed - from).limit_length(reach)
	accepted = accepted.clamp(HllHouseLayout.WORLD.position, HllHouseLayout.WORLD.end)
	var before := HllHouseLayout.room_at(from)
	_where[actor] = accepted
	_where_at[actor] = now
	var after := HllHouseLayout.room_at(accepted)
	if after != before:
		engine.report_room(actor, after)
	return accepted


# --- requests ---------------------------------------------------------------------------


## One request from `actor`. Returns the engine's answer; a request the host cannot make
## sense of is refused with a reason and changes nothing.
func act(actor: StringName, payload: Variant) -> HllHouseholdResult:
	var shape := _shape_problem(payload)
	if not shape.is_empty():
		return HllHouseholdResult.refuse(HllHouseholdResult.Code.INVALID, shape)
	var data: Dictionary = payload
	if data.has("x"):
		report_position(actor, Vector2(float(data["x"]), float(data["y"])))
	if HllVisitor.GESTURES.has(StringName(data["verb"])):
		return _gesture(actor, StringName(data["verb"]))
	var request := _engine_request(actor, data)
	if request.has("problem"):
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.INVALID, String(request["problem"])
		)
	var distance := _distance_to(actor, StringName(data.get("at", "")))
	return engine.handle(actor, _now(), room_of(actor), distance, request)


## A baby waves at the neighbour or pranks them. Only by day, only while the neighbour is in the
## house and close to where the host believes the baby is.
func _gesture(actor: StringName, gesture: StringName) -> HllHouseholdResult:
	var day := engine.day
	var second := engine.second
	if visitor == null or engine.phase != Phase.Id.DAY or not visitor.present(day, second):
		return HllHouseholdResult.refuse(HllHouseholdResult.Code.UNAVAILABLE, "Nobody is visiting.")
	if not visitor.in_reach(day, second, position_of(actor)):
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.TOO_FAR, "The neighbour is too far away."
		)
	visitor.react(gesture, day, second)
	var result := HllHouseholdResult.new()
	result.reason = GESTURE_LINES[gesture]
	return result


## The baby says a parent saw it. Believed only when the household's parent is in the
## baby's room and the last claim was long enough ago. The third catch of a day plops the
## baby in the crib; the third at bedtime fails the escape. Returns
## {"accepted", "reason", "caught", "plopped", "failed", "result"}.
func claim_seen(actor: StringName, bedtime: bool) -> Dictionary:
	var out: Dictionary = {
		"accepted": false, "reason": "", "caught": 0, "plopped": false, "failed": false
	}
	if not _where.has(actor):
		out["reason"] = "Who is that?"
		return out
	var now := _now()
	if now - int(_seen_at.get(actor, -SEEN_GAP_MSEC)) < SEEN_GAP_MSEC:
		out["reason"] = "Already seen."
		return out
	var parent_room := floor_room(engine.supervision()["parent_room"])
	if parent_room != room_of(actor):
		out["reason"] = "The parent is not in this room."
		return out
	var result := engine.report_seen(actor)
	if not result.ok():
		out["reason"] = result.reason
		return out
	_seen_at[actor] = now
	var count := HllHouseholdRules.register_caught(int(_caught.get(actor, 0)), bedtime)
	_caught[actor] = int(count["caught"])
	_failed[actor] = bool(count["failed"]) or bool(_failed.get(actor, false))
	if count["plopped"]:
		place(actor, HllHouseLayout.BABY_START if bedtime else HllHouseLayout.CRIB_PLOP)
	out.merge({"accepted": true, "result": result}, true)
	out.merge(count, true)
	return out


## The household's parent room as a room that can catch a baby, or &"" when the parent is in
## the bedroom: a parent there is asleep or resting and sees nobody, so the bedroom is the one
## room a baby can sneak into while the parent is in it.
static func floor_room(room: StringName) -> StringName:
	if room == &"bedroom" or not HllHouseLayout.FLOOR_ROOMS.has(room):
		return &""
	return room


func caught_of(actor: StringName) -> int:
	return int(_caught.get(actor, 0))


## True when the baby got out of the nursery at bedtime (the host measured it), and was not
## put back by the third catch.
func escaped(actor: StringName) -> bool:
	return (
		engine.escape.stage_of(actor) == HllEscape.Stage.OUT and not bool(_failed.get(actor, false))
	)


# --- what the players see ---------------------------------------------------------------


## The household as one baby sees it. Plain data, small enough for one network message.
func snapshot(actor: StringName) -> Dictionary:
	var supervision := engine.supervision()
	var held: Array[String] = []
	for item in engine.ledger.held_by(actor):
		held.append(String(engine.ledger.kind_of(item)))
	held.sort()
	var lines: Array[String] = []
	var next_room := floor_room(engine.parent_next_room())
	if next_room != &"":
		lines.append(_short("The parent will check the %s next." % next_room))
	for line in engine.explain().slice(0, EXPLAIN_LINES - lines.size()):
		lines.append(_short(line))
	return {
		"phase": int(engine.phase),
		"second": engine.second,
		"suspicion": engine.suspicion.value,
		"tier": int(supervision["tier"]),
		"label": _short(String(supervision["label"])),
		"parent_room": String(floor_room(supervision["parent_room"])),
		"parent_next": String(next_room),
		"activity": _short(String(supervision["activity"])),
		"parent_speed": float(supervision["parent_speed"]),
		"view_mult": float(supervision["view_mult"]),
		"explain": lines,
		"needs": _needs_lines(actor),
		"held": held,
		"stage": int(engine.escape.stage_of(actor)) if engine.escape.stages.has(actor) else 0,
		"dog_friend": engine.dog_friend,
		"vase_gone": engine.ledger.is_gone(HllHouseItems.VASE),
		"flashlight_free":
		engine.ledger.spot_of(HllHouseItems.FLASHLIGHT) == HllHouseItems.SPOT_SHELF,
		"caught": caught_of(actor),
		"dawn": _dawn_of(actor),
		"visitor": _visitor_view(),
	}


## The neighbour as a screen shows them: text and numbers only, or {} when nobody is here.
func _visitor_view() -> Dictionary:
	if visitor == null or engine.phase != Phase.Id.DAY:
		return {}
	var shown := visitor.view(engine.day, engine.second)
	if not shown.is_empty():
		shown["line"] = _short(String(shown["line"]))
	return shown


## The faces of the same household for every baby, for one broadcast.
func snapshots() -> Dictionary:
	var out: Dictionary = {}
	for baby in engine.babies():
		out[String(baby)] = snapshot(baby)
	return out


## Events of a result, cut down to what a screen needs: small plain values only.
static func public_events(result: HllHouseholdResult) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in result.events:
		if out.size() >= EVENT_LIMIT:
			break
		var shown: Dictionary = {}
		for key: Variant in event:
			var value: Variant = event[key]
			if value is StringName or value is String:
				shown[String(key)] = _short(String(value))
			elif value is int or value is bool or value is float:
				shown[String(key)] = value
		var entry: Variant = event.get("entry")
		if entry is Dictionary:
			shown["reason"] = _short(String(entry.get("reason", "")))
			shown["delta"] = float(entry.get("delta", 0.0))
		out.append(shown)
	return out


## A refusal or an answer as plain data.
static func answer_of(result: HllHouseholdResult) -> Dictionary:
	return {
		"ok": result.ok(),
		"code": int(result.code),
		"reason": _short(result.reason),
		"duplicate": result.duplicate,
		"events": public_events(result),
	}


# --- internals --------------------------------------------------------------------------


func _now() -> int:
	return int(clock.call()) if clock.is_valid() else 0


## The shape a request must have before the host looks at what it asks.
static func request_spec() -> Dictionary:
	var short := {"type": "string", "max": MAX_KIND_LENGTH}
	var coordinate := {"type": "number", "min": -MAX_COORDINATE, "max": MAX_COORDINATE}
	return {
		"type": "dict",
		"strict": true,
		"required": ["id", "verb"],
		"fields":
		{
			"id": {"type": "string", "max": HllHouseholdEngine.MAX_ID_LENGTH},
			"verb": short,
			"kind": short,
			"at": short,
			"spot": short,
			"target": short,
			"x": coordinate,
			"y": coordinate,
		},
	}


func _shape_problem(payload: Variant) -> String:
	if not HllSchema.validate(payload, request_spec()).is_empty():
		return "That request makes no sense."
	if (payload as Dictionary).has("x") != (payload as Dictionary).has("y"):
		return "That place makes no sense."
	return ""


## The engine's own request for one of ours: the item named by kind, the spot named by a
## short word. Returns {"problem"} when the kind or the spot is not one the house has.
func _engine_request(actor: StringName, data: Dictionary) -> Dictionary:
	var out: Dictionary = {"id": data["id"], "verb": data["verb"]}
	var verb := StringName(data["verb"])
	var kind := StringName(data.get("kind", ""))
	if data.has("target"):
		out["target"] = data["target"]
	match verb:
		&"take":
			var item := _item_to_take(actor, kind)
			if item == &"":
				return {"problem": "There is nothing like that to take."}
			out["item"] = String(item)
		&"drop":
			var item := _held_of_kind(actor, kind)
			var spot := _drop_spot(actor, StringName(data.get("spot", "")))
			if item == &"" or spot == &"":
				return {"problem": "You are not holding that."}
			out["item"] = String(item)
			out["spot"] = String(spot)
		&"eat", &"feed_dog", &"distract":
			var item := _held_of_kind(actor, kind)
			if item == &"":
				return {"problem": "You are not holding that."}
			out["item"] = String(item)
	return out


func _item_to_take(actor: StringName, kind: StringName) -> StringName:
	if kind == HllHouseItems.BLANKET:
		var blanket := HllHouseItems.blanket_of(actor)
		return blanket if engine.ledger.has_item(blanket) else &""
	if not TAKE_SPOTS.has(kind):
		return &""
	var found: Array[StringName] = []
	for item in engine.ledger.items_at(TAKE_SPOTS[kind]):
		if engine.ledger.kind_of(item) == kind:
			found.append(item)
	found.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return found[0] if not found.is_empty() else &""


func _held_of_kind(actor: StringName, kind: StringName) -> StringName:
	var found: Array[StringName] = []
	for item in engine.ledger.held_by(actor):
		if engine.ledger.kind_of(item) == kind:
			found.append(item)
	found.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return found[0] if not found.is_empty() else &""


func _drop_spot(actor: StringName, name: StringName) -> StringName:
	if name == CRIB_SPOT_NAME:
		return HllHouseItems.crib_spot(actor)
	return DROP_SPOTS.get(name, &"")


## How far the baby stands from the named interactable. INF when none is named or the host
## has no such thing, so every rule about reach refuses.
func _distance_to(actor: StringName, at: StringName) -> float:
	if not REACH_KEYS.has(at):
		return INF
	var spot := HllHouseLayout.interactable_position(at)
	return position_of(actor).distance_to(spot) if spot.is_finite() else INF


func _needs_lines(actor: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in engine.needs_report(actor):
		(
			out
			. append(
				{
					"need": String(row["need"]),
					"level": float(row["level"]),
					"state": String(row["state"]),
					"label": _short(String(row["label"])),
					"hint": _short(String(row["hint"])),
				}
			)
		)
	return out


## How the dawn went for this baby ("clean", "detected", "late"...), or "" while it is still
## out.
func _dawn_of(actor: StringName) -> String:
	for entry in engine.escape.dawn_results:
		if entry["actor"] == actor:
			return String(entry["result"])
	return ""


static func _short(text: String) -> String:
	return text.substr(0, TEXT_LIMIT)
