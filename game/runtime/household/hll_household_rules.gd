class_name HllHouseholdRules
extends RefCounted
## Pure household rules: interaction effects, suspicion, being caught and
## the parent's vision. No nodes, so every rule is unit-testable.

const SUSPICION_MAX: float = 100.0
const VASE_SUSPICION: float = 25.0
const SEEN_SUSPICION: float = 15.0
const CATCH_LIMIT: int = 3
const SNEAK_RANGE_MULT: float = 0.6
const NOTICE_RADIUS: float = 36.0
const DECAY_PER_SECOND: float = 0.6
const BEDTIME_SPEED_BONUS: float = 0.8

const Q_SUSPICION: StringName = &"suspicion"
const Q_CAUGHT: StringName = &"caught_today"
const Q_COOKIE_POCKET: StringName = &"cookie_pocket"


static func add_suspicion(state: CampaignState, amount: float) -> float:
	var value: float = clampf(float(state.get_q(Q_SUSPICION, 0.0)) + amount, 0.0, SUSPICION_MAX)
	state.set_q(Q_SUSPICION, value)
	return value


static func decay_suspicion(value: float, delta: float) -> float:
	return maxf(value - DECAY_PER_SECOND * delta, 0.0)


## Bedtime parent speed multiplier: 1.0 when calm, up to 1.8 at full suspicion.
static func bedtime_parent_speed_mult(suspicion: float) -> float:
	return 1.0 + clampf(suspicion / SUSPICION_MAX, 0.0, 1.0) * BEDTIME_SPEED_BONUS


## Does the parent notice the target? Wedge vision plus a small notice circle.
## Hidden targets are never seen. Sneaking shortens the range and the circle.
static func parent_sees(
	parent_pos: Vector2,
	facing: Vector2,
	target_pos: Vector2,
	view_range: float,
	half_angle_deg: float,
	hidden: bool = false,
	sneaking: bool = false
) -> bool:
	if hidden:
		return false
	var mult: float = SNEAK_RANGE_MULT if sneaking else 1.0
	var offset: Vector2 = target_pos - parent_pos
	var dist: float = offset.length()
	if dist <= NOTICE_RADIUS * mult:
		return true
	if dist > view_range * mult or facing.length_squared() < 0.0001:
		return false
	return absf(facing.angle_to(offset)) <= deg_to_rad(half_angle_deg)


## Wedge outline in local coordinates for drawing (apex first).
static func vision_polygon(
	facing: Vector2, view_range: float, half_angle_deg: float, steps: int = 10
) -> PackedVector2Array:
	var points := PackedVector2Array([Vector2.ZERO])
	var half: float = deg_to_rad(half_angle_deg)
	var base: float = facing.angle()
	for i in range(steps + 1):
		var a: float = base - half + (2.0 * half) * float(i) / float(steps)
		points.append(Vector2.from_angle(a) * view_range)
	return points


## Applies one interaction to the state. Returns
## {ok, line, mischief, alarm, rush}. `mischief` makes the parent care if
## they see it, `alarm` sends the parent to investigate, `rush` is a sugar rush.
static func apply_interaction(kind: StringName, state: CampaignState) -> Dictionary:
	var result: Dictionary = {
		"ok": false, "line": "", "mischief": false, "alarm": false, "rush": false
	}
	match kind:
		&"flashlight":
			if state.has_flag(&"has_flashlight"):
				result["line"] = "You already have the flashlight."
			else:
				state.set_q(&"has_flashlight", true)
				result.merge(
					{"ok": true, "mischief": true, "line": "FLASHLIGHT! Spooky time."}, true
				)
		&"vase":
			if state.has_flag(&"vase_broken"):
				result["line"] = "It is already in a hundred pieces."
			else:
				state.set_q(&"vase_broken", true)
				add_suspicion(state, VASE_SUSPICION)
				result.merge({"ok": true, "mischief": true, "alarm": true, "line": "CRASH!"}, true)
		&"dog":
			if state.has_flag(&"dog_friend"):
				result["line"] = "The dog licks your whole face."
			elif state.has_flag(Q_COOKIE_POCKET):
				state.set_q(&"dog_friend", true)
				state.set_q(Q_COOKIE_POCKET, false)
				result.merge({"ok": true, "line": "Best friends forever."}, true)
			else:
				result["line"] = "The dog stares at your empty hands."
		&"cookie_jar":
			state.set_q(&"cookies_eaten", int(state.get_q(&"cookies_eaten", 0)) + 1)
			state.set_q(Q_COOKIE_POCKET, true)
			result.merge(
				{"ok": true, "mischief": true, "rush": true, "line": "NOM! Sugar rush!"}, true
			)
	return result


## Registers one catch. Day: the third catch plops the baby in the crib and
## resets the count. Bedtime: each catch sends the baby back, the third fails the escape.
## Returns {caught, plopped, failed}.
static func register_caught(state: CampaignState, bedtime: bool) -> Dictionary:
	add_suspicion(state, SEEN_SUSPICION)
	var caught: int = int(state.get_q(Q_CAUGHT, 0)) + 1
	var plopped: bool = false
	var failed: bool = false
	if bedtime:
		failed = caught >= CATCH_LIMIT
		plopped = not failed
	elif caught >= CATCH_LIMIT:
		plopped = true
		caught = 0
	state.set_q(Q_CAUGHT, caught)
	return {"caught": caught, "plopped": plopped, "failed": failed}
