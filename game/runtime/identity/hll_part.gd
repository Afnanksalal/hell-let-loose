class_name HllPart
extends Resource
## A character part: one body, face, outfit, hair or headwear choice. Everything a
## part draws and every rule about combining it is data on the resource, behind a
## stable id, so art can be replaced without touching saves, messages or code.
##
## Rules: `blocks_tags` refuses another equipped part that carries a listed tag (the
## refusal holds from either side), and `requires_tags` needs every listed tag on some
## other equipped part. Tags are free words that content defines.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const SLOT_BODY: StringName = &"body"
const SLOT_FACE: StringName = &"face"
const SLOT_OUTFIT: StringName = &"outfit"
const SLOT_HAIR: StringName = &"hair"
const SLOT_HEADWEAR: StringName = &"headwear"
## Every slot, in menu order.
const SLOTS: Array[StringName] = [SLOT_BODY, SLOT_FACE, SLOT_OUTFIT, SLOT_HAIR, SLOT_HEADWEAR]
## A character must have a part in each of these.
const REQUIRED_SLOTS: Array[StringName] = [SLOT_BODY, SLOT_FACE, SLOT_OUTFIT]
const CATEGORY_BODY: StringName = &"body"
const CATEGORY_CLOTHING: StringName = &"clothing"
const CATEGORY_ACCESSORY: StringName = &"accessory"
const CATEGORIES: Array[StringName] = [CATEGORY_BODY, CATEGORY_CLOTHING, CATEGORY_ACCESSORY]
const ANCHOR_ORIGIN: StringName = &"origin"
## Attachment points a body defines. Other parts place their layers at one of them.
const ANCHORS: Array[StringName] = [&"origin", &"head", &"face", &"crown"]
const MAX_LAYERS: int = 8
const MAX_TAGS: int = 16

@export var id: StringName = &""
@export var display_name: String = ""
@export var slot: StringName = &"body"
@export var layers: Array[HllPartLayer] = []
@export var tags: Array[StringName] = []
@export var blocks_tags: Array[StringName] = []
@export var requires_tags: Array[StringName] = []
## The reason shown when this part refuses another: "<this> cannot be worn with <other>:
## <conflict_note>."
@export var conflict_note: String = ""
## The sentence shown when a part this one needs is missing, for example "The bow needs
## hair to clip onto."
@export var requires_note: String = ""
## Bodies only: anchor id -> Vector2 position from the centre of the art canvas.
@export var anchors: Dictionary = {}
## Order inside the part picker, low first.
@export var sort_order: int = 0


## The category the picker groups this part under.
static func category_of(part_slot: StringName) -> StringName:
	match part_slot:
		SLOT_BODY, SLOT_FACE:
			return CATEGORY_BODY
		SLOT_OUTFIT:
			return CATEGORY_CLOTHING
		SLOT_HAIR, SLOT_HEADWEAR:
			return CATEGORY_ACCESSORY
	return &""


func category() -> StringName:
	return category_of(slot)


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)


## The position of an anchor on this body. Parts that are not bodies define none, so
## this returns the origin for them.
func anchor(anchor_id: StringName) -> Vector2:
	var value: Variant = anchors.get(anchor_id, Vector2.ZERO)
	return value if value is Vector2 else Vector2.ZERO


## What is wrong with this part on its own, or an empty list. Rules that need other
## parts are checked by HllIdentityCatalog.
func problems() -> Array[String]:
	var out: Array[String] = []
	if not SLOTS.has(slot):
		out.append("slot '%s' is not a slot" % slot)
	if display_name.strip_edges().is_empty():
		out.append("display_name is empty")
	if layers.is_empty() or layers.size() > MAX_LAYERS:
		out.append("needs 1 to %d layers" % MAX_LAYERS)
	for i in layers.size():
		if layers[i] == null:
			out.append("layer %d is missing" % i)
			continue
		for problem in layers[i].problems():
			out.append("layer %d: %s" % [i, problem])
	for list: Array[StringName] in [tags, blocks_tags, requires_tags]:
		if list.size() > MAX_TAGS:
			out.append("more than %d tags in one list" % MAX_TAGS)
		for tag in list:
			if RegEx.create_from_string(ID_PATTERN).search(String(tag)) == null:
				out.append("tag '%s' is not lower snake case" % tag)
	for tag in blocks_tags:
		if tags.has(tag):
			out.append("blocks its own tag '%s'" % tag)
	if slot == SLOT_BODY:
		for anchor_id in ANCHORS:
			if not anchors.get(anchor_id) is Vector2:
				out.append("body has no position for anchor '%s'" % anchor_id)
	elif not anchors.is_empty():
		out.append("only a body defines anchors")
	return out
