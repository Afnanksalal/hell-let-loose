class_name HouseholdFixture
extends RefCounted
## Builds households for the household tests, and small helpers to drive them.

const ANA: StringName = &"ana"
const BO: StringName = &"bo"

var tuning: HllHouseholdTuning
var engine: HllHouseholdEngine
var clock: HllFakeClock
var _n: int = 0


func _init(
	seed_value: int = 1,
	babies: Array[StringName] = [ANA, BO],
	p_tuning: HllHouseholdTuning = null
) -> void:
	tuning = p_tuning if p_tuning != null else HllHouseholdTuning.load_default()
	engine = HllHouseholdEngine.new()
	clock = HllFakeClock.new()
	var problem := engine.setup(seed_value, tuning, babies)
	assert(problem.is_empty(), problem)


func req(verb: String, item: String = "", spot: String = "", target: String = "") -> Dictionary:
	_n += 1
	var payload: Dictionary = {"id": "r%d" % _n, "verb": verb}
	if item != "":
		payload["item"] = item
	if spot != "":
		payload["spot"] = spot
	if target != "":
		payload["target"] = target
	return payload


## Sends a request as the host would: the clock now, the room and distance it measured.
func send(
	actor: StringName, verb: String, room: StringName, item: String = "", distance: float = 10.0
) -> HllHouseholdResult:
	return engine.handle(actor, clock.now_msec, room, distance, req(verb, item))


func send_full(
	actor: StringName, room: StringName, payload: Variant, distance: float = 10.0
) -> HllHouseholdResult:
	return engine.handle(actor, clock.now_msec, room, distance, payload)


func wait(seconds: int) -> HllHouseholdResult:
	clock.advance(seconds * 1000)
	return engine.advance(clock.now_msec)


## Moves to a phase and returns the result.
func go(target: Phase.Id) -> HllHouseholdResult:
	var next_day: int = engine.day + 1 if target == Phase.Id.DAY else engine.day
	return engine.enter_phase(target, next_day, clock.now_msec)


## Plays a full day cycle with nobody doing anything: sunset, night, dawn, result, day.
func idle_cycle() -> void:
	go(Phase.Id.SUNSET)
	wait(5)
	go(Phase.Id.NIGHT)
	go(Phase.Id.DAWN)
	wait(engine.tuning.dawn_seconds)
	go(Phase.Id.RESULT)
	go(Phase.Id.DAY)


## Takes the cookie from the jar and returns its id.
func take_cookie(actor: StringName) -> StringName:
	for item in engine.ledger.items_at(HllHouseItems.SPOT_JAR):
		var answer := send(actor, "take", "kitchen", String(item))
		if answer.ok():
			return item
	return &""


## A copy of the shipped tuning that a test may change without touching the shared one.
static func tuning_copy() -> HllHouseholdTuning:
	return HllHouseholdTuning.load_default().duplicate(true) as HllHouseholdTuning
