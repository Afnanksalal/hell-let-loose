class_name HllIdentityFixture
extends RefCounted
## Builders for the identity tests: parts made in code, registries that hold only them,
## and the shipped content as a composer.


## The shipped content, as a composer. Loaded once for the whole run.
static func shipped() -> HllComposer:
	return HllComposer.new(HllContent.shared())


## A part with one layer. `tags`, `blocks` and `requires` are tag lists.
static func part(
	id: StringName,
	slot: StringName,
	tags: Array[StringName] = [],
	blocks: Array[StringName] = [],
	requires: Array[StringName] = [],
	art: StringName = &"baby_body"
) -> HllPart:
	var out := HllPart.new()
	out.id = id
	out.display_name = String(id).capitalize()
	out.slot = slot
	var layer := HllPartLayer.new()
	layer.art = art
	layer.z = 10 * (HllPart.SLOTS.find(slot) + 1)
	layer.attach = &"head" if slot != HllPart.SLOT_BODY else &"origin"
	out.layers.append(layer)
	out.tags = tags
	out.blocks_tags = blocks
	out.requires_tags = requires
	if slot == HllPart.SLOT_BODY:
		for anchor in HllPart.ANCHORS:
			out.anchors[anchor] = Vector2.ZERO
	return out


## The three default parts the game falls back to.
static func defaults() -> Array[HllPart]:
	return [
		part(&"body_baby", HllPart.SLOT_BODY),
		part(&"face_happy", HllPart.SLOT_FACE),
		part(&"outfit_onesie", HllPart.SLOT_OUTFIT),
	]


## A registry holding only `parts` (and the real poses when `with_poses`).
static func registry_of(parts: Array[HllPart], with_poses: bool = false) -> HllRegistry:
	var registry := HllRegistry.new()
	HllIdentityCatalog.declare(registry)
	for p in parts:
		registry.add(HllIdentityCatalog.KIND_PART, p)
	if with_poses:
		registry.scan_dir(HllIdentityCatalog.KIND_POSE, HllIdentityCatalog.POSE_DIR)
	return registry


static func composer_of(parts: Array[HllPart]) -> HllComposer:
	return HllComposer.new(registry_of(parts))


## A pose with keys at the given times, all at rest, then `edit` may change them.
static func pose(id: StringName, key_count: int = 3, loop: bool = true) -> HllPose:
	var out := HllPose.new()
	out.id = id
	out.display_name = String(id).capitalize()
	out.loop = loop
	for i in key_count:
		var key := HllPoseKey.new()
		key.time = float(i) / float(key_count - 1)
		out.keys.append(key)
	return out


## A look with the given parts (slot -> id) and the default colours.
static func look_of(parts: Dictionary) -> HllLook:
	var look := HllLook.new()
	for slot: StringName in parts:
		look.parts[slot] = StringName(parts[slot])
	return look


## A uniform random look over the shipped parts, with no regard for the rules. Used to
## feed the composer inputs that are often invalid.
static func wild_look(rng: HllTestRng, composer: HllComposer) -> HllLook:
	var look := HllLook.new()
	for slot in HllPart.SLOTS:
		if rng.chance(0.15) and not HllPart.REQUIRED_SLOTS.has(slot):
			continue
		var choices: Array[StringName] = []
		for p in composer.parts_in_slot(slot):
			choices.append(p.id)
		if choices.is_empty() or rng.chance(0.04):
			look.parts[slot] = &"part_that_is_gone"
		else:
			look.parts[slot] = rng.pick(choices)
	for role in HllLookColors.ROLES:
		look.colors[role] = rng.int_in(0, HllLookColors.count(role) - 1)
	return look
