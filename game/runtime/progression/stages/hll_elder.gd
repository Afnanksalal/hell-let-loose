class_name HllElder
extends RefCounted
## A character of a past generation who lives on as a grown-up of the next one (D153).
##
## An elder is a record, not a player: id, role, personality traits read from the character's
## history, what they were known for and the memories they keep. Presence falls a little each
## season (D154); lines and help follow it. What the elder remembers never shrinks: the
## `known_for` and `remembered` lists are fixed when the elder is made, so a faded elder is
## still a part of the world (an echo) with no power, no lines and no help.
## Only cosmetics carry between generations, and those are heirlooms (HllLegacy), not here.

const ROLE_ECHO: StringName = &"echo"
const MAX_KNOWN: int = 12
const MAX_SEASONS: int = 100000

var id: StringName = &""
var role: StringName = HllElderConfig.ROLE_NEIGHBOUR
var origin_generation: int = 1
## trait -> 0..100
var traits: Dictionary = {}
var known_for: Array[StringName] = []
var remembered: Array[String] = []
## How many seasons of fading this elder has lived through.
var seasons: int = 0


## 1.0 when new, falling by the role's fade each season; 0 for an echo or once faded.
func presence(config: HllElderConfig) -> float:
	if role == ROLE_ECHO:
		return 0.0
	return clampf(1.0 - config.fade_of(role) * float(seasons), 0.0, 1.0)


func is_active(config: HllElderConfig) -> bool:
	return presence(config) > 0.0


## How many lines the elder may speak in one day: shrinks with presence, never above the role's
## maximum, zero once faded.
func lines_per_day(config: HllElderConfig) -> int:
	var p := presence(config)
	if p <= 0.0:
		return 0
	return clampi(ceili(float(config.lines_of(role)) * p - 0.000001), 1, config.lines_of(role))


## How much help the elder gives (0..1): the role's help scaled by presence.
func help(config: HllElderConfig) -> float:
	return config.help_of(role) * presence(config)


func dominant_trait() -> StringName:
	var best: StringName = HllStageProfile.TRAITS[0]
	for trait_id in HllStageProfile.TRAITS:
		if int(traits.get(trait_id, 0)) > int(traits.get(best, 0)):
			best = trait_id
	return best


## The elder's name as text: the character id with spaces and a capital.
func display_name() -> String:
	return String(id).replace("_", " ").capitalize()


func to_dict() -> Dictionary:
	var table: Dictionary = {}
	for trait_id: StringName in traits:
		table[trait_id] = int(traits[trait_id])
	var known: Array = []
	for verb in known_for:
		known.append(String(verb))
	return {
		"role": String(role),
		"origin_generation": origin_generation,
		"traits": table,
		"known_for": known,
		"remembered": remembered.duplicate(),
		"seasons": seasons,
	}


static func from_dict(actor: StringName, raw: Dictionary) -> HllElder:
	var out := HllElder.new()
	out.id = actor
	out.role = StringName(raw["role"] as String)
	out.origin_generation = int(raw["origin_generation"])
	for trait_id: Variant in raw["traits"]:
		out.traits[StringName(trait_id)] = int(raw["traits"][trait_id])
	for verb: Variant in raw["known_for"]:
		out.known_for.append(StringName(verb as String))
	for record: Variant in raw["remembered"]:
		out.remembered.append(String(record))
	out.seasons = int(raw["seasons"])
	return out


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllStageProfile.ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required": ["role", "origin_generation", "traits", "known_for", "remembered", "seasons"],
		"fields":
		{
			"role": {"type": "string", "pattern": "^(parent|neighbour|echo)$"},
			"origin_generation": {"type": "int", "min": 1, "max": 9999},
			"traits":
			{
				"type": "dict",
				"max": 8,
				"key_max": 32,
				"values": {"type": "int", "min": 0, "max": 100},
			},
			"known_for": {"type": "array", "max": MAX_KNOWN, "items": id_text},
			"remembered":
			{"type": "array", "max": MAX_KNOWN, "items": {"type": "string", "max": 64}},
			"seasons": {"type": "int", "min": 0, "max": MAX_SEASONS},
		},
	}
