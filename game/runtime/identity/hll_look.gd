class_name HllLook
extends RefCounted
## The identity of a character as stable ids: one part id per slot and one colour index
## per colour role. Nothing else describes how a character looks, so this is all that is
## saved, sent over the network and compared. Drawing is HllCharacterPlan's job.
##
## Wire and save form:
##   {"v": 1, "parts": {"body": "body_baby", ...}, "colors": {"skin": 0, "clothing": 1, "hair": 0}}
## `parse` checks the shape of untrusted data. Whether the ids exist and fit together
## is the composer's decision (HllComposer), because it needs the content registry.

const VERSION: int = 1
const MAX_PARTS: int = 8
const DEFAULT_PARTS: Dictionary = {
	&"body": &"body_baby",
	&"face": &"face_happy",
	&"outfit": &"outfit_onesie",
}

## slot -> part id (StringName). A slot that is not here is empty.
var parts: Dictionary = {}
## colour role -> index (int). Always holds every role.
var colors: Dictionary = {&"skin": 0, &"clothing": 0, &"hair": 0}


## What `parse` produced.
class Parsed:
	extends RefCounted
	var look: HllLook = null
	var error: String = ""

	func ok() -> bool:
		return look != null


## The look of a new player: the default part of every required slot, first colours.
static func default_look() -> HllLook:
	var look := HllLook.new()
	for slot: StringName in DEFAULT_PARTS:
		look.parts[slot] = DEFAULT_PARTS[slot]
	return look


func copy() -> HllLook:
	var out := HllLook.new()
	out.parts = parts.duplicate()
	out.colors = colors.duplicate()
	return out


func part_id(slot: StringName) -> StringName:
	return StringName(parts.get(slot, &""))


## A copy with `slot` set to `id`, or emptied when `id` is empty.
func with_part(slot: StringName, id: StringName) -> HllLook:
	var out := copy()
	if id == &"":
		out.parts.erase(slot)
	else:
		out.parts[slot] = id
	return out


func with_color(role: StringName, index: int) -> HllLook:
	var out := copy()
	out.colors[role] = index
	return out


func equals(other: HllLook) -> bool:
	return other != null and signature() == other.signature()


## A text that is the same for equal looks and different for different ones.
func signature() -> String:
	var bits: PackedStringArray = []
	for slot in HllPart.SLOTS:
		bits.append("%s=%s" % [slot, part_id(slot)])
	for role in HllLookColors.ROLES:
		bits.append("%s#%d" % [role, int(colors.get(role, 0))])
	return "|".join(bits)


func to_wire() -> Dictionary:
	var wire_parts: Dictionary = {}
	for slot in HllPart.SLOTS:
		if parts.has(slot):
			wire_parts[String(slot)] = String(parts[slot])
	var wire_colors: Dictionary = {}
	for role in HllLookColors.ROLES:
		wire_colors[String(role)] = int(colors.get(role, 0))
	return {"v": VERSION, "parts": wire_parts, "colors": wire_colors}


static func wire_spec() -> Dictionary:
	var color_spec := {"type": "int", "min": 0, "max": HllLookColors.MAX_COLORS - 1}
	return {
		"type": "dict",
		"strict": true,
		"required": ["v", "parts", "colors"],
		"fields":
		{
			"v": {"type": "int", "min": VERSION, "max": VERSION},
			"parts":
			{
				"type": "dict",
				"max": MAX_PARTS,
				"key_max": 16,
				"values": {"type": "string", "pattern": HllPart.ID_PATTERN},
			},
			"colors":
			{
				"type": "dict",
				"strict": true,
				"required": ["skin", "clothing", "hair"],
				"fields": {"skin": color_spec, "clothing": color_spec, "hair": color_spec},
			},
		},
	}


## Checks untrusted data and builds a look from it. Refuses a wrong shape, an unknown
## slot name and a colour index outside its palette. It does not look at the content.
static func parse(raw: Variant) -> Parsed:
	var out := Parsed.new()
	var problem := HllSchema.validate(raw, wire_spec())
	if not problem.is_empty():
		out.error = problem
		return out
	var data: Dictionary = raw
	var look := HllLook.new()
	for key: Variant in data["parts"]:
		var slot := StringName(String(key))
		if not HllPart.SLOTS.has(slot):
			out.error = "unknown slot '%s'" % slot
			return out
		look.parts[slot] = StringName(String(data["parts"][key]))
	for role in HllLookColors.ROLES:
		var index := int(data["colors"][String(role)])
		if index >= HllLookColors.count(role):
			out.error = "%s colour %d does not exist" % [role, index]
			return out
		look.colors[role] = index
	out.look = look
	return out


## Reads a look from saved data that passed the player schema. Unlike `parse` it keeps what
## it can: a slot this build does not know is left out and a colour past its palette wraps,
## so a save written by another build still gives the player a character. Returns null for
## data of the wrong shape.
static func restore(raw: Variant) -> HllLook:
	if not HllSchema.validate(raw, wire_spec()).is_empty():
		return null
	var look := HllLook.new()
	for key: Variant in (raw as Dictionary)["parts"]:
		var slot := StringName(String(key))
		if HllPart.SLOTS.has(slot):
			look.parts[slot] = StringName(String((raw as Dictionary)["parts"][key]))
	for role in HllLookColors.ROLES:
		look.colors[role] = posmod(
			int((raw as Dictionary)["colors"][String(role)]), maxi(HllLookColors.count(role), 1)
		)
	return look


## True for the old lobby payload: {"onesie": int, "skin": int} with no parts.
static func is_legacy(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	for key: String in ["parts", "colors", "v"]:
		if (raw as Dictionary).has(key):
			return false
	return true


## The look an old save or an old client meant: default parts, the onesie as the
## clothing colour and the skin as the skin tone. An index past a palette wraps, as it
## always did when drawn. Anything that is not a whole number from 0 to 15 counts as zero.
static func from_legacy(onesie: Variant, skin: Variant) -> HllLook:
	var look := default_look()
	look.colors[HllLookColors.ROLE_CLOTHING] = _wrapped(onesie, HllLookColors.ROLE_CLOTHING)
	look.colors[HllLookColors.ROLE_SKIN] = _wrapped(skin, HllLookColors.ROLE_SKIN)
	return look


## The onesie and skin indices of this look, for art that still draws by index.
func legacy_indices() -> Dictionary:
	return {
		"onesie": int(colors.get(HllLookColors.ROLE_CLOTHING, 0)),
		"skin": int(colors.get(HllLookColors.ROLE_SKIN, 0)),
	}


static func _wrapped(value: Variant, role: StringName) -> int:
	var whole := false
	if value is int:
		whole = true
	elif value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		whole = true
	if not whole or int(value) < 0 or int(value) >= HllLookColors.MAX_COLORS:
		return 0
	return posmod(int(value), maxi(HllLookColors.count(role), 1))
