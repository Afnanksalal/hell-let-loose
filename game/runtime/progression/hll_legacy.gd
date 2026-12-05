class_name HllLegacy
extends RefCounted
## The generation record of a campaign (D084, D087): which generation is playing, each
## character's aging stage, the archives of earlier generations and the heirlooms (chronicle
## records) the next generation inherits. It is the `legacy` section of the campaign save.
##
## A stage is stored per character id and never touches the character's looks, name,
## unlocks or memories, so an age change cannot change who the character is.

const SAVE_VERSION: int = 1
const MAX_ACTORS: int = 16
const MAX_ARCHIVES: int = 64
const MAX_HEIRLOOMS: int = 256
const DIGEST_PATTERN: String = "^[0-9a-f]{64}$"

var generation: int = 1
## Empty until a finale is recorded; then one of HllInheritance.endings.
var ending: StringName = &""
## actor id -> {"stage": int, "since_day": int}
var stages: Dictionary = {}
## Each archive: {generation, file, digest, ending, day}.
var archives: Array[Dictionary] = []
## Each heirloom: {id, kind, source, day, generation, remembered}.
var heirlooms: Array[Dictionary] = []


## Registers a character at stage 0 on `day` if it is not known yet. Returns false for an
## id that is not valid or when the party is full.
func register_actor(actor: StringName, day: int) -> bool:
	if stages.has(actor):
		return true
	var pattern := RegEx.create_from_string(HllProgressData.ID_PATTERN)
	if pattern.search(String(actor)) == null or stages.size() >= MAX_ACTORS:
		return false
	stages[actor] = {"stage": 0, "since_day": day}
	return true


func stage_of(actor: StringName) -> int:
	return int((stages.get(actor, {}) as Dictionary).get("stage", -1))


func since_day_of(actor: StringName) -> int:
	return int((stages.get(actor, {}) as Dictionary).get("since_day", 0))


## actor -> stage index for the given actors, for HllMixedParty.resolve. An actor that is
## not registered is left out.
func stages_of(actors: Array[StringName]) -> Dictionary:
	var out: Dictionary = {}
	for actor in actors:
		if stages.has(actor):
			out[actor] = stage_of(actor)
	return out


func to_dict() -> Dictionary:
	var table: Dictionary = {}
	for actor: StringName in stages:
		table[actor] = (stages[actor] as Dictionary).duplicate()
	return {
		"version": SAVE_VERSION,
		"generation": generation,
		"ending": String(ending),
		"stages": table,
		"archives": archives.duplicate(true),
		"heirlooms": heirlooms.duplicate(true),
	}


static func from_dict(raw: Dictionary) -> HllLegacy:
	var legacy := HllLegacy.new()
	legacy.generation = int(raw["generation"])
	legacy.ending = StringName(raw["ending"] as String)
	for actor: Variant in raw["stages"]:
		legacy.stages[StringName(actor)] = (raw["stages"][actor] as Dictionary).duplicate()
	for item: Dictionary in raw["archives"]:
		legacy.archives.append(item.duplicate())
	for item: Dictionary in raw["heirlooms"]:
		legacy.heirlooms.append(item.duplicate())
	return legacy


static func empty_dict() -> Dictionary:
	return HllLegacy.new().to_dict()


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllProgressData.ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required": ["generation", "ending", "stages", "archives", "heirlooms"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"ending": {"type": "string", "max": 32},
			"stages":
			{
				"type": "dict",
				"max": MAX_ACTORS,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["stage", "since_day"],
					"fields":
					{
						"stage": {"type": "int", "min": 0, "max": 32},
						"since_day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
					},
				},
			},
			"archives":
			{
				"type": "array",
				"max": MAX_ARCHIVES,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["generation", "file", "digest", "ending", "day"],
					"fields":
					{
						"generation": {"type": "int", "min": 1, "max": 9999},
						"file": {"type": "string", "min": 1, "max": 240},
						"digest": {"type": "string", "pattern": DIGEST_PATTERN},
						"ending": {"type": "string", "max": 32},
						"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
					},
				},
			},
			"heirlooms":
			{
				"type": "array",
				"max": MAX_HEIRLOOMS,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "kind", "source", "day", "generation", "remembered"],
					"fields":
					{
						"id": id_text,
						"kind": id_text,
						"source": id_text,
						"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
						"generation": {"type": "int", "min": 1, "max": 9999},
						"remembered": {"type": "bool"},
					},
				},
			},
		},
	}
