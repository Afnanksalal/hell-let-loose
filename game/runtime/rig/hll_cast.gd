class_name HllCast
extends RefCounted
## Which rig and which voice a character of the game uses: the parents, the neighbours who
## visit, the visitors, the elders of an earlier generation and the mentors.

const MOM: StringName = &"mom"
const DAD: StringName = &"dad"
const DOG: StringName = &"biscuit"
## Voice ids of the parents (Voice cast).
const MOM_VOICE: StringName = &"mum"
const DAD_VOICE: StringName = &"dad"
const NEIGHBOUR_VOICES: Array[StringName] = [&"neighbour_a", &"neighbour_b"]
const ELDER_VOICES: Array[StringName] = [&"elder_gran", &"elder_gramps"]
const NEIGHBOUR_RIGS: Array[StringName] = [
	&"neighbour_borrow",
	&"neighbour_casserole",
	&"neighbour_clipboard",
	&"neighbour_gossip",
	&"neighbour_parrot",
]
const VISITOR_RIGS: Array[StringName] = [
	&"visitor_babysitter", &"visitor_daycare_teacher", &"visitor_grandma"
]
## The elder rig of a personality trait (HllElder.traits): the soft, the stern and the wild.
const ELDER_BY_TRAIT: Dictionary = {
	&"warmth": &"elder_soft",
	&"order": &"elder_stern",
	&"courage": &"elder_stern",
	&"mischief": &"elder_wild",
	&"wit": &"elder_wild",
}
const ELDER_DEFAULT: StringName = &"elder_soft"


## The parent who is on duty: dad takes the night watch, mom the day.
static func parent_rig(night: bool) -> StringName:
	return DAD if night else MOM


static func parent_voice(night: bool) -> StringName:
	return DAD_VOICE if night else MOM_VOICE


## The rig of a visiting neighbour or visitor id (`visitor_neighbour_borrow`, `neighbour_gossip`,
## `visitor_grandma` ...). An id with no rig of its own gets one of the neighbours, the same
## one every time, so a custom visitor still has a face.
static func visitor_rig(id: StringName) -> StringName:
	var s := String(id)
	var bare := s.trim_prefix("visitor_")
	for candidate: String in [
		s, bare, "neighbour_" + bare.trim_prefix("neighbour_"), "visitor_" + bare
	]:
		if HllRigLibrary.rig(StringName(candidate)) != null:
			return StringName(candidate)
	return NEIGHBOUR_RIGS[absi(hash(s)) % NEIGHBOUR_RIGS.size()]


## The rig of an elder: the soft, stern or wild one, by the strongest personality trait.
static func elder_rig(elder: HllElder) -> StringName:
	if elder == null:
		return ELDER_DEFAULT
	var best: StringName = &""
	var best_value := -1
	var names: Array = elder.traits.keys()
	names.sort()
	for trait_name: Variant in names:
		var value := int(elder.traits[trait_name])
		if value > best_value and ELDER_BY_TRAIT.has(StringName(str(trait_name))):
			best_value = value
			best = StringName(str(trait_name))
	return ELDER_BY_TRAIT.get(best, ELDER_DEFAULT)


## The voice an elder speaks with: the stern rig is the grandfather, the others the grandmother.
static func elder_voice(rig_id: StringName) -> StringName:
	return &"elder_gramps" if rig_id == &"elder_stern" else &"elder_gran"


## The rig of a mentor archetype (`grumpy_grandpa` ...), or &"" when it has none.
static func mentor_rig(archetype: StringName) -> StringName:
	var id := StringName("mentor_%s" % archetype)
	return id if HllRigLibrary.rig(id) != null else &""
