class_name HllPartLayer
extends Resource
## One drawn layer of a part. The art is named by id (a file under assets/characters/),
## never by path, so replacing the art changes no save, message or rule.

const ART_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const TINT_NONE: StringName = &"none"
const TINT_SKIN: StringName = &"skin"
const TINT_CLOTHING: StringName = &"clothing"
const TINT_HAIR: StringName = &"hair"
const TINTS: Array[StringName] = [TINT_NONE, TINT_SKIN, TINT_CLOTHING, TINT_HAIR]
## The rig group a pose moves: the torso layers or the head layers.
const GROUP_TORSO: StringName = &"torso"
const GROUP_HEAD: StringName = &"head"
const GROUPS: Array[StringName] = [GROUP_TORSO, GROUP_HEAD]
const MIN_Z: int = 0
const MAX_Z: int = 99
const MAX_OFFSET: float = 128.0
const MIN_SCALE: float = 0.25
const MAX_SCALE: float = 4.0

## The art id: `assets/characters/<art>.png` (the layered fallback; rigs draw the game).
@export var art: StringName = &""
## Draw order across the whole character, low first. Equal values keep slot order.
@export_range(0, 99) var z: int = 0
## The body anchor this layer is placed at (see HllPart.ANCHORS).
@export var attach: StringName = &"origin"
## Extra offset from the anchor, in art pixels.
@export var offset: Vector2 = Vector2.ZERO
@export var scale: Vector2 = Vector2.ONE
## Which colour role tints the layer (see HllLookColors).
@export var tint: StringName = &"none"
@export var group: StringName = &"torso"


## What is wrong with this layer, or an empty list.
func problems() -> Array[String]:
	var out: Array[String] = []
	if RegEx.create_from_string(ART_PATTERN).search(String(art)) == null:
		out.append("art id '%s' is not lower snake case" % art)
	if z < MIN_Z or z > MAX_Z:
		out.append("z %d is outside %d to %d" % [z, MIN_Z, MAX_Z])
	if not HllPart.ANCHORS.has(attach):
		out.append("attach '%s' is not an anchor" % attach)
	if not _finite(offset) or absf(offset.x) > MAX_OFFSET or absf(offset.y) > MAX_OFFSET:
		out.append("offset is outside %d pixels" % int(MAX_OFFSET))
	if (
		not _finite(scale)
		or minf(scale.x, scale.y) < MIN_SCALE
		or maxf(scale.x, scale.y) > MAX_SCALE
	):
		out.append("scale is outside %s to %s" % [MIN_SCALE, MAX_SCALE])
	if not TINTS.has(tint):
		out.append("tint '%s' is not a colour role" % tint)
	if not GROUPS.has(group):
		out.append("group '%s' is not a rig group" % group)
	return out


static func _finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)
