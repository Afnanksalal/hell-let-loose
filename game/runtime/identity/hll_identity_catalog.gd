class_name HllIdentityCatalog
extends RefCounted
## The identity content as registry kinds: the parts a character is built from and the
## poses it moves with. HllContent declares and scans them with the other kinds, and
## `validate` is part of HllContent.check, so the smoke test refuses content that would
## draw wrongly or could never be worn.

const KIND_PART: StringName = &"part"
const KIND_POSE: StringName = &"pose"
const PART_DIR: String = "res://game/data/identity/parts"
const POSE_DIR: String = "res://game/data/identity/poses"
const ART_DIR: String = "res://assets/characters/"


static func declare(registry: HllRegistry) -> void:
	registry.declare(KIND_PART, &"HllPart", Callable(), part_texts)
	registry.declare(KIND_POSE, &"HllPose", Callable(), pose_texts)


static func scan(registry: HllRegistry) -> void:
	registry.scan_dir(KIND_PART, PART_DIR)
	registry.scan_dir(KIND_POSE, POSE_DIR)


static func part_texts(resource: Resource) -> Dictionary:
	return {"name": (resource as HllPart).display_name}


static func pose_texts(resource: Resource) -> Dictionary:
	return {"name": (resource as HllPose).display_name}


## Whether the base rig of at least one age stage draws `part`: a swap frame named after the
## part in a rig slot of the part's identity slot (HllCharacterView.identity_slot), the slot's
## own default frame, or, for a face, the face anim of the same id.
static func drawn_on_rig(part: HllPart) -> bool:
	for age in HllRigLibrary.AGES:
		var rig := HllRigLibrary.base_rig(age)
		if rig == null:
			continue
		if part.slot == HllPart.SLOT_FACE and rig.anims.has(part.id):
			return true
		for slot: StringName in rig.slots:
			if HllCharacterView.identity_slot(slot) != part.slot:
				continue
			var piece: HllRigData.Piece = rig.slots[slot]
			if piece.frames.has(part.id) or piece.default_frame == part.id:
				return true
	return false


## The resource path of an art id.
static func art_path(art: StringName) -> String:
	return "%s%s.png" % [ART_DIR, art]


## Problems with the identity content in `registry`, sorted. Empty when every part is
## well formed, its art exists, every slot has choices, the default look is allowed and
## every part can be worn in at least one allowed character, and every pose is within
## the limits and the four required poses exist.
static func validate(registry: HllRegistry) -> Array[String]:
	var out: Array[String] = []
	var composer := HllComposer.new(registry)
	var tags: Dictionary = {}
	for id in registry.ids(KIND_PART):
		var part := composer.part_of(id)
		for tag in part.tags:
			tags[tag] = true
	for id in registry.ids(KIND_PART):
		var part := composer.part_of(id)
		for problem in part.problems():
			out.append("part '%s': %s" % [id, problem])
		if not drawn_on_rig(part):
			out.append("part '%s': no base rig draws it (no swap frame or face anim)" % id)
		for tag in part.requires_tags:
			if not tags.has(tag):
				out.append("part '%s': requires tag '%s' that no part has" % [id, tag])
		for tag in part.blocks_tags:
			if not tags.has(tag):
				out.append("part '%s': blocks tag '%s' that no part has" % [id, tag])
	out.append_array(_slot_problems(registry, composer))
	out.append_array(_pose_problems(registry))
	out.sort()
	return out


static func _slot_problems(registry: HllRegistry, composer: HllComposer) -> Array[String]:
	var out: Array[String] = []
	for slot in HllPart.REQUIRED_SLOTS:
		if composer.parts_in_slot(slot).is_empty():
			out.append("slot '%s': has no part" % slot)
	for slot: StringName in HllLook.DEFAULT_PARTS:
		var part := composer.part_of(HllLook.DEFAULT_PARTS[slot])
		if part == null or part.slot != slot:
			out.append(
				"default %s '%s' is not a %s part" % [slot, HllLook.DEFAULT_PARTS[slot], slot]
			)
	var defaults := composer.check(HllLook.default_look())
	for line in defaults.messages():
		out.append("default look: %s" % line)
	for id in registry.ids(KIND_PART):
		var part := composer.part_of(id)
		if not HllPart.SLOTS.has(part.slot):
			continue
		var seed_look := HllLook.new()
		seed_look.parts[part.slot] = id
		if composer.complete(seed_look) == null:
			out.append("part '%s': cannot be worn in any allowed character" % id)
	return out


static func _pose_problems(registry: HllRegistry) -> Array[String]:
	var out: Array[String] = []
	for id in registry.ids(KIND_POSE):
		var pose := registry.get_resource(KIND_POSE, id) as HllPose
		for problem in pose.problems():
			out.append("pose '%s': %s" % [id, problem])
	for required in HllPose.REQUIRED:
		if not registry.has(KIND_POSE, required):
			out.append("pose '%s': is required and missing" % required)
	return out
