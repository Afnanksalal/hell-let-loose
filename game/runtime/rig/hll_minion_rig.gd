class_name HllMinionRig
extends RefCounted
## Dresses the shared minion rig (`assets/characters/minions/rig.json`, D238) with the parts
## of one generated minion.
##
## The rig has one swap slot per kind of HllBossPart, whose frames are part ids. The five
## ids of a minion (HllEnemy.parts, in HllBossPart.Kind order) pick one frame in each slot.
## Bodies differ in shape, so the rig file carries `body_anchors`: per body part id, where the
## arms, legs, face and weak-point badge sit. They are written onto the bones of this rig only.

const RIG_ID: StringName = &"minions"
## Slot of each part kind, in HllBossPart.Kind order: body, trait, ability, weakness, quirk.
const SLOTS: Array[StringName] = [&"body", &"trait", &"ability", &"weak", &"quirk"]
const WEAK_CLOSED: StringName = &"closed"

static var _anchors: Dictionary = {}
static var _anchors_loaded: bool = false


## A fitted minion actor for the part ids `parts`, or null when the minion rig is missing or
## the ids do not name frames of it.
static func create(parts: PackedStringArray, p_height: float = 0.0) -> HllRigActor:
	var actor := HllRigActor.create(RIG_ID, p_height)
	if actor == null:
		return null
	if not dress(actor, parts):
		actor.free()
		return null
	actor.fit(p_height)
	return actor


## Picks the part frames and places the bones. False when `parts` does not fit the rig.
static func dress(actor: HllRigActor, parts: PackedStringArray) -> bool:
	if parts.size() != SLOTS.size():
		return false
	var data := actor.rig.data
	for i in SLOTS.size():
		var piece: HllRigData.Piece = data.slots.get(SLOTS[i])
		if piece == null:
			return false
		if SLOTS[i] == &"weak":
			# The weak-point badge stays closed until the weak point opens (`show_weak`).
			continue
		if not piece.frames.has(StringName(parts[i])):
			return false
		actor.rig.set_swap(SLOTS[i], StringName(parts[i]))
	var anchors: Dictionary = body_anchors().get(String(parts[0]), {})
	for bone: String in anchors:
		var at: Array = anchors[bone]
		actor.rig.set_bone_pos(StringName(bone), Vector2(float(at[0]), float(at[1])))
	return true


## Shows the weakness badge of the minion (`parts[3]`) while its weak point is open.
static func show_weak(actor: HllRigActor, parts: PackedStringArray, open: bool) -> void:
	if parts.size() != SLOTS.size():
		return
	var piece: HllRigData.Piece = actor.rig.data.slots.get(&"weak")
	if piece == null:
		return
	var frame := StringName(parts[3])
	if not open or not piece.frames.has(frame):
		frame = WEAK_CLOSED
	actor.rig.set_swap(&"weak", frame)


## body part id -> {bone: [x, y]} from the rig file.
static func body_anchors() -> Dictionary:
	if not _anchors_loaded:
		_anchors_loaded = true
		var path := HllRigLibrary.CHAR_DIR.path_join(String(RIG_ID)).path_join("rig.json")
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if raw is Dictionary and (raw as Dictionary).get("body_anchors") is Dictionary:
			_anchors = (raw as Dictionary)["body_anchors"]
	return _anchors


static func clear_cache() -> void:
	_anchors = {}
	_anchors_loaded = false
