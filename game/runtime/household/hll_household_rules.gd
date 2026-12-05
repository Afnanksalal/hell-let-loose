class_name HllHouseholdRules
extends RefCounted
## Pure rules of the household scene: the parent's vision and the three-strikes count.
## No nodes, so every rule is unit-testable. Everything that changes the household (items,
## needs, suspicion, powers, the crib escape) is HllHouseholdEngine's.

## The top of the suspicion bar the HUD draws. It matches the engine's tuning.
const SUSPICION_MAX: float = 100.0
const CATCH_LIMIT: int = 3
const SNEAK_RANGE_MULT: float = 0.6
const NOTICE_RADIUS: float = 36.0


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


## Counts one more time the parent saw the baby. By day the third time plops the baby in
## the crib and the count starts again. At bedtime each time sends the baby back to the
## start and the third fails the escape. `caught` is how many times it happened before.
## Returns {caught, plopped, failed}.
static func register_caught(caught: int, bedtime: bool) -> Dictionary:
	var count: int = maxi(caught, 0) + 1
	var plopped: bool = false
	var failed: bool = false
	if bedtime:
		failed = count >= CATCH_LIMIT
		plopped = not failed
	elif count >= CATCH_LIMIT:
		plopped = true
		count = 0
	return {"caught": count, "plopped": plopped, "failed": failed}
