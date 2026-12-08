class_name HllPose
extends Resource
## An animation as data: a looping or one-shot list of keyframes that move two rig
## groups, torso and head. Every part layer belongs to one group, so a pose animates
## any combination of parts and a new part needs no new animation.
##
## Limits keep any pose readable on any body: the head may not drift further than
## MAX_HEAD_REACH pixels from the torso, nothing rotates past MAX_ROTATION degrees and
## scale stays between MIN_SCALE and MAX_SCALE. HllIdentityCatalog.validate enforces
## them at load, so a pose that would pull a head off its body does not ship.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const IDLE: StringName = &"idle"
const MOVE: StringName = &"move"
const INTERACT: StringName = &"interact"
const ATTACK: StringName = &"attack"
## Poses every character has.
const REQUIRED: Array[StringName] = [IDLE, MOVE, INTERACT, ATTACK]
const MAX_KEYS: int = 16
const MIN_DURATION: float = 0.2
const MAX_DURATION: float = 4.0
const MAX_ROTATION: float = 20.0
const MAX_HEAD_REACH: float = 24.0
const MAX_TORSO_REACH: float = 24.0
const MIN_SCALE: float = 0.6
const MAX_SCALE: float = 1.5

@export var id: StringName = &""
@export var display_name: String = ""
@export var duration_sec: float = 1.0
## A looping pose wraps from its last key to its first. A one-shot holds its last key.
@export var loop: bool = true
@export var keys: Array[HllPoseKey] = []


## The group transforms at `elapsed` seconds. Returns
## {"torso": {offset, rotation, scale}, "head": {offset, rotation, scale}}.
## Keys run from time 0 to time 1, so a loop wraps without a jump.
func sample(elapsed: float) -> Dictionary:
	if keys.size() < 2:
		return _rest()
	var span := maxf(duration_sec, MIN_DURATION)
	var phase := fposmod(elapsed, span) / span if loop else clampf(elapsed / span, 0.0, 1.0)
	for i in range(1, keys.size()):
		var next := keys[i]
		if phase <= next.time:
			var prev := keys[i - 1]
			var width := next.time - prev.time
			return _blend(prev, next, (phase - prev.time) / width if width > 0.0 else 1.0)
	return _blend(keys[keys.size() - 1], keys[keys.size() - 1], 0.0)


## What is wrong with this pose, or an empty list.
func problems() -> Array[String]:
	var out: Array[String] = []
	if RegEx.create_from_string(ID_PATTERN).search(String(id)) == null:
		out.append("id is not lower snake case")
	if display_name.strip_edges().is_empty():
		out.append("display_name is empty")
	if not is_finite(duration_sec) or duration_sec < MIN_DURATION or duration_sec > MAX_DURATION:
		out.append("duration must be %s to %s seconds" % [MIN_DURATION, MAX_DURATION])
	if keys.size() < 2 or keys.size() > MAX_KEYS:
		out.append("needs 2 to %d keys" % MAX_KEYS)
	var previous := -1.0
	for i in keys.size():
		var key := keys[i]
		if key == null:
			out.append("key %d is missing" % i)
			continue
		if not is_finite(key.time) or key.time < 0.0 or key.time > 1.0 or key.time <= previous:
			out.append("key %d: time must rise from 0 to 1" % i)
		previous = key.time
		out.append_array(_key_problems(i, key))
	if keys.size() >= 2 and keys[0] != null and keys[keys.size() - 1] != null:
		if keys[0].time != 0.0 or keys[keys.size() - 1].time != 1.0:
			out.append("keys must start at time 0 and end at time 1")
		elif loop and not _same_pose(keys[0], keys[keys.size() - 1]):
			out.append("a looping pose must end where it starts")
	return out


func _key_problems(index: int, key: HllPoseKey) -> Array[String]:
	var out: Array[String] = []
	var where := "key %d" % index
	var vectors: Array[Vector2] = [
		key.torso_offset, key.torso_scale, key.head_offset, key.head_scale
	]
	for v in vectors:
		if not is_finite(v.x) or not is_finite(v.y):
			out.append("%s: a value is not finite" % where)
			return out
	if not is_finite(key.torso_rotation) or not is_finite(key.head_rotation):
		out.append("%s: a rotation is not finite" % where)
		return out
	if key.torso_offset.length() > MAX_TORSO_REACH:
		out.append("%s: torso moves more than %d pixels" % [where, int(MAX_TORSO_REACH)])
	if (key.head_offset - key.torso_offset).length() > MAX_HEAD_REACH:
		out.append(
			"%s: head leaves the torso by more than %d pixels" % [where, int(MAX_HEAD_REACH)]
		)
	if absf(key.torso_rotation) > MAX_ROTATION or absf(key.head_rotation) > MAX_ROTATION:
		out.append("%s: rotation is past %d degrees" % [where, int(MAX_ROTATION)])
	for s in [key.torso_scale, key.head_scale]:
		if minf(s.x, s.y) < MIN_SCALE or maxf(s.x, s.y) > MAX_SCALE:
			out.append("%s: scale is outside %s to %s" % [where, MIN_SCALE, MAX_SCALE])
	return out


static func _rest() -> Dictionary:
	return {
		"torso": {"offset": Vector2.ZERO, "rotation": 0.0, "scale": Vector2.ONE},
		"head": {"offset": Vector2.ZERO, "rotation": 0.0, "scale": Vector2.ONE},
	}


static func _blend(a: HllPoseKey, b: HllPoseKey, weight: float) -> Dictionary:
	return {
		"torso":
		{
			"offset": a.torso_offset.lerp(b.torso_offset, weight),
			"rotation": lerpf(a.torso_rotation, b.torso_rotation, weight),
			"scale": a.torso_scale.lerp(b.torso_scale, weight),
		},
		"head":
		{
			"offset": a.head_offset.lerp(b.head_offset, weight),
			"rotation": lerpf(a.head_rotation, b.head_rotation, weight),
			"scale": a.head_scale.lerp(b.head_scale, weight),
		},
	}


static func _same_pose(a: HllPoseKey, b: HllPoseKey) -> bool:
	return (
		a.torso_offset.is_equal_approx(b.torso_offset)
		and a.head_offset.is_equal_approx(b.head_offset)
		and is_equal_approx(a.torso_rotation, b.torso_rotation)
		and is_equal_approx(a.head_rotation, b.head_rotation)
		and a.torso_scale.is_equal_approx(b.torso_scale)
		and a.head_scale.is_equal_approx(b.head_scale)
	)
