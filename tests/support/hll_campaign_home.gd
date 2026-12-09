class_name HllCampaignHome
extends RefCounted
## The household's three played phases for the headless campaign driver: the day, the crib
## escape at bedtime and the walk home at dawn. It plays the baby the way the house scene does,
## through the same pieces: what a thing in the house asks of the household is
## HllHouseActions.plan, every request goes through the home front's HllHouseLink, and the
## baby's walk is a position the host believes only as far as a baby can have walked.

## How far a walking baby gets in a second, in pixels (a baby walks 150 and rushes 270).
const WALK_SPEED: float = 200.0
## The household is moved on in steps of at most this many seconds.
const STEP_SEC: float = 5.0
## The things a day's walk may visit, and how often each is picked (a chance in 100).
const DAY_STOPS: Array = [
	[&"bottle", 70],
	[&"blanket", 60],
	[&"cookie_jar", 70],
	[&"dog", 80],
	[&"flashlight", 40],
	[&"vase", 25],
]
## The share of bedtimes the baby tucks its blanket into the crib first, as a decoy.
const DECOY_CHANCE: float = 0.8
const REACHED: float = 60.0

## The driver that owns this helper. Held weakly: the driver holds this helper, and a strong
## reference both ways is a cycle that reference counting never frees (every resource the
## campaign loaded stayed in use at exit).
var driver: HllCampaignDriver:
	get:
		return _driver_ref.get_ref() as HllCampaignDriver if _driver_ref != null else null
## What the last phase did: requests the household accepted and refused, by verb.
var accepted: Dictionary = {}
var refused: Dictionary = {}
## True when the last bedtime got the baby out of the nursery and to the door.
var escaped: bool = false
## The seconds of the household clock the last call used.
var seconds_used: float = 0.0

var _driver_ref: WeakRef = null


func _init(p_driver: HllCampaignDriver) -> void:
	_driver_ref = weakref(p_driver)


# --- the day -------------------------------------------------------------------------------


## The day: a seeded walk through the house, then the rest of the day passes. Returns the
## requests the household accepted.
func play_day() -> int:
	var rng := driver.rng_for("day")
	var length := float(HllHouseholdTuning.load_default().day_seconds)
	var used := 0.0
	var count := 0
	for stop in _day_stops(rng):
		if used >= length - 10.0:
			break
		used += _walk_to(HllHouseLayout.interactable_position(stop))
		var taken := _use(stop, Phase.Id.DAY)
		count += taken
		used += 1.0
		driver.home.advance(1.0)
	_pass(length - used)
	seconds_used = length
	return count


## The stops of today's walk: each one with its chance, in a seeded order.
func _day_stops(rng: RandomNumberGenerator) -> Array[StringName]:
	var chosen: Array[StringName] = []
	for entry: Array in DAY_STOPS:
		if rng.randi_range(1, 100) <= int(entry[1]):
			chosen.append(entry[0] as StringName)
	var ordered: Array[StringName] = []
	while not chosen.is_empty():
		ordered.append(chosen.pop_at(rng.randi_range(0, chosen.size() - 1)))
	# Whoever raids the jar goes on to the dog, where the cookie is worth the most.
	if ordered.has(&"cookie_jar") and not ordered.has(&"dog"):
		ordered.append(&"dog")
	return ordered


# --- bedtime -------------------------------------------------------------------------------


## Bedtime: climb out of the crib one step a second, tuck the blanket in as a decoy, walk to
## the front door. The household decides what counts (the parent's checks can put the baby
## back). Reports the result as the house scene does. Returns true when the baby got out.
func play_bedtime() -> bool:
	var rng := driver.rng_for("bedtime")
	var host := driver.home.host
	var actor := driver.actor
	var limit := float(HllHouseholdTuning.load_default().sunset_seconds)
	var door := HllHouseLayout.interactable_position(&"door")
	var decoy := rng.randf() < DECOY_CHANCE
	var used := 0.0
	escaped = false
	while used < limit and not escaped:
		used += 1.0
		var stage := host.engine.escape.stage_of(actor)
		if stage == HllEscape.Stage.IN_CRIB or stage == HllEscape.Stage.CLIMBING:
			if host.position_of(actor) != HllHouseLayout.BABY_START:
				host.place(actor, HllHouseLayout.BABY_START)
			_request(&"climb", {"at": "crib"}, HllHouseLayout.BABY_START)
			driver.home.advance(1.0)
		elif decoy:
			decoy = false
			used += _tuck_blanket()
		else:
			used += _step_toward(door, 1.0) - 1.0
			escaped = host.position_of(actor).distance_to(door) <= REACHED
	driver.home.report_bedtime(escaped, host.position_of(actor))
	seconds_used = used
	return escaped


## The baby on the nursery floor fetches its blanket and leaves it in the crib. Returns the
## seconds it took.
func _tuck_blanket() -> float:
	var used := _walk_to(HllHouseLayout.interactable_position(&"blanket"))
	_use(&"blanket", Phase.Id.SUNSET)
	if driver.home.link.holds(&"blanket"):
		used += _walk_to(HllHouseLayout.interactable_position(&"crib"))
		_use(&"crib", Phase.Id.SUNSET)
	driver.home.advance(1.0)
	return used + 1.0


# --- dawn ----------------------------------------------------------------------------------


## Dawn: walk home from the door and climb into the crib before the parent wakes. Returns the
## household's result for the baby ("clean", "detected", "late" or "stayed_in", or "" when
## the dawn has no result for it).
func play_dawn() -> String:
	var host := driver.home.host
	var actor := driver.actor
	var limit := float(HllHouseholdTuning.load_default().dawn_seconds)
	var crib := HllHouseLayout.interactable_position(&"crib")
	var used := 0.0
	while used < limit and not host.engine.dawn_finished:
		if host.engine.escape.dawn_resolved():
			break
		if host.position_of(actor).distance_to(crib) <= 70.0:
			_use(&"crib", Phase.Id.DAWN)
			used += 1.0
			driver.home.advance(1.0)
		else:
			used += _step_toward(crib, 1.0)
	seconds_used = used
	for entry in host.engine.escape.dawn_results:
		if entry["actor"] == actor:
			return String(entry["result"])
	return ""


# --- moving and asking ------------------------------------------------------------------------


## Walks the baby to `target` and lets the household time pass. Returns the seconds it took.
func _walk_to(target: Vector2) -> float:
	var here := driver.home.host.position_of(driver.actor)
	var seconds := here.distance_to(target) / WALK_SPEED
	var left := seconds
	while left > 0.0:
		var part := minf(left, STEP_SEC)
		driver.home.advance(part)
		left -= part
	driver.home.link.report_position(target)
	return seconds


## A walk of `seconds` toward `target`, as far as the baby gets. Returns the seconds used.
func _step_toward(target: Vector2, seconds: float) -> float:
	var here := driver.home.host.position_of(driver.actor)
	var next := here.move_toward(target, WALK_SPEED * seconds)
	driver.home.advance(seconds)
	driver.home.link.report_position(next)
	return seconds


## Does what pressing "interact" at `kind` asks, step by step, and stops at the first refusal.
## Returns how many requests the household accepted.
func _use(kind: StringName, phase: Phase.Id) -> int:
	var link := driver.home.link
	var plan := HllHouseActions.plan(kind, phase, link.view, "")
	var taken := 0
	if not bool(plan["usable"]):
		return 0
	for step: Dictionary in plan["steps"]:
		var fields := step.duplicate()
		fields.erase("verb")
		var verb := StringName(step["verb"])
		var answer: Dictionary = {}
		link.request(
			verb,
			fields,
			driver.home.host.position_of(driver.actor),
			func(told: Dictionary) -> void: answer.merge(told, true)
		)
		if bool(answer.get("ok", false)):
			taken += 1
			accepted[verb] = int(accepted.get(verb, 0)) + 1
		else:
			refused[verb] = int(refused.get(verb, 0)) + 1
			break
	return taken


func _request(verb: StringName, fields: Dictionary, pos: Vector2) -> void:
	var answer: Dictionary = {}
	driver.home.link.request(
		verb, fields, pos, func(told: Dictionary) -> void: answer.merge(told, true)
	)
	if bool(answer.get("ok", false)):
		accepted[verb] = int(accepted.get(verb, 0)) + 1
	else:
		refused[verb] = int(refused.get(verb, 0)) + 1


## Lets `seconds` of the household's day pass.
func _pass(seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		var part := minf(left, STEP_SEC)
		driver.home.advance(part)
		left -= part
