class_name HllInheritance
extends RefCounted
## The contract for a generation change, as data (game/data/aging/inheritance.json, D087):
## what transfers, what is archived and what starts fresh. `next_payload` builds the next
## generation's campaign payload from the finished one. It is pure and deterministic: the
## same payload and ending always give the same result, and it never changes its input.
##
## Transfers: personal files (never opened here), the listed world flags and the listed item
## kinds, and cosmetics (through the gear section). Upgrades do not carry (D259). Archives: the whole finished save (see
## HllGenerationTransition) and its chronicle, kept as heirlooms. Starts fresh: day count,
## journal, story progress, household needs, memories, habits, resource balances and paid
## reward ids.

const PATH: String = "res://game/data/aging/inheritance.json"

var problems: Array[String] = []
var endings: Array[StringName] = []
var final_stage: StringName = &""
var finale_flag: StringName = &""
var keep_upgrades: bool = false
var world_flags: Array[StringName] = []
var item_kinds: Array[StringName] = []
var max_heirlooms: int = 64


static func load_default() -> HllInheritance:
	var text := FileAccess.get_file_as_string(PATH)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		var broken := HllInheritance.new()
		broken.problems.append("%s cannot be read as a JSON object" % PATH)
		return broken
	return from_dict(HllSaveCodec.revive(json.data) as Dictionary)


static func from_dict(raw: Dictionary) -> HllInheritance:
	var out := HllInheritance.new()
	out._load(raw)
	return out


func is_valid() -> bool:
	return problems.is_empty()


func has_ending(id: StringName) -> bool:
	return endings.has(id)


## "" when this payload may start a generation change, else why not. The finale flag must be
## set and some character must have reached the final stage.
func readiness(payload: Dictionary, ages: HllAgeRules) -> String:
	var campaign: Dictionary = payload["campaign"]
	var qualities: Dictionary = campaign["qualities"]
	if not bool(qualities.get(String(finale_flag), false)):
		return "the finale is not complete"
	var final_index := ages.index_of(final_stage)
	if final_index < 0:
		return "the final stage is not an aging stage"
	var stages: Dictionary = (payload["legacy"] as Dictionary)["stages"]
	for actor: Variant in stages:
		if int((stages[actor] as Dictionary)["stage"]) >= final_index:
			return ""
	return "no character has reached %s" % final_stage


## The next generation's payload. `archive` is the entry for the finished generation:
## {generation, file, digest, ending, day}. `ending` must be one of `endings`.
func next_payload(old: Dictionary, ending: StringName, archive: Dictionary) -> Dictionary:
	var campaign: Dictionary = old["campaign"]
	var legacy := HllLegacy.from_dict(old["legacy"])
	var book_data: Dictionary = old["chronicle"]
	var next_generation := legacy.generation + 1
	var qualities: Dictionary = {}
	for flag in world_flags:
		if (campaign["qualities"] as Dictionary).has(String(flag)):
			qualities[String(flag)] = campaign["qualities"][String(flag)]
	var items: Dictionary = {}
	for item_id: Variant in old["items"]["items"] as Dictionary:
		var item: Dictionary = old["items"]["items"][item_id]
		if item_kinds.has(StringName(item["kind"] as String)):
			items[item_id] = item.duplicate()
	var progress := HllCampaignProgress.from_dict(old["progression"])
	progress.clear_for_next_generation(keep_upgrades)
	var new_legacy := HllLegacy.new()
	new_legacy.generation = next_generation
	new_legacy.ending = ending
	new_legacy.archives = legacy.archives.duplicate(true)
	new_legacy.archives.append(archive.duplicate())
	new_legacy.heirlooms = _heirlooms(legacy.heirlooms, book_data, old["memory"], old["habits"])
	var seed_text := "%d:%d" % [int(campaign["rng_seed"]), next_generation]
	var next := {
		"campaign":
		{
			"version": CampaignState.SAVE_VERSION,
			"qualities": qualities,
			"journal": [],
			"rng_seed": seed_text.hash(),
			"day_index": 0,
		},
		"memory": HllMemory.new().to_dict(),
		"habits": HllMemory.new().to_dict(),
		"items": {"items": items},
		"household": HllHouseholdEngine.fresh_save(_babies_of(old)),
		"story": HllStoryJournal.new().to_dict(),
		"progression": progress.to_dict(),
		"legacy": new_legacy.to_dict(),
		"chronicle": _fresh_chronicle(next_generation),
		"stages": _next_stages(old),
		"social": _next_social(old, legacy, qualities, next_generation, int(campaign["rng_seed"])),
		"gear": _next_gear(old),
	}
	# The world layer (D210): the novelty history and the world carry on, the reputation starts.
	next.merge(HllWorldSections.next_generation(old))
	# The world remembers the patterns and the bosses; the body states stay with the old babies.
	next.merge(HllBattleSections.inherit(old))
	return next


## The `stages` section of the next generation: the finished generation's adults become its
## elders (D153) and nothing else of the stage book carries (D155).
func _next_stages(old: Dictionary) -> Dictionary:
	var book := HllStageBook.from_dict(old["stages"])
	var cast := HllElderCast.derive(
		old, book, HllStageCatalogue.load_default(), HllElderConfig.load_default()
	)
	return HllSaveCodec.plain_data(cast.to_dict())


## The `social` section of the next generation (D223): keepsakes carry as heirlooms, the
## adults of the finished generation become mentors, and tokens, trust, open quests and
## lessons start again.
func _next_social(
	old: Dictionary, legacy: HllLegacy, qualities: Dictionary, next_generation: int, seed_value: int
) -> Dictionary:
	var data := HllSocialData.load_default()
	var social := HllSocialState.from_dict(old["social"], data)
	var memory := HllMemory.from_dict(old["memory"])
	var habits := HllMemory.from_dict(old["habits"], HllLoopRules.habit_config())
	var book := HllMemoryBook.from_dict(
		old["chronicle"], HllMemoryRules.load_default(), memory, habits
	)
	var final_index := _final_index()
	var adults: Array[StringName] = []
	var actors: Array = legacy.stages.keys()
	actors.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for actor: StringName in actors:
		if legacy.stage_of(actor) >= final_index:
			adults.append(actor)
	var state := CampaignState.new()
	state.day_index = int((old["campaign"] as Dictionary)["day_index"])
	state.rng_seed = seed_value
	for flag: Variant in qualities:
		state.set_q(StringName(flag as String), qualities[flag])
	social.next_generation(book, adults, next_generation, state)
	return HllSaveCodec.plain_data(social.to_dict())


## The babies of the finished household, so the next generation's fresh household is for the
## same babies and the game takes it instead of starting a new one (D260).
static func _babies_of(old: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	var household: Variant = old.get("household")
	if household is Dictionary and (household as Dictionary).get("babies") is Array:
		for name: Variant in (household as Dictionary)["babies"]:
			if name is String and not (name as String).is_empty():
				out.append(StringName(name as String))
	if out.is_empty():
		out.append(&"baby_1")
	return out


## The `gear` section of the next generation (D224): only cosmetics come along, as heirlooms.
static func _next_gear(old: Dictionary) -> Dictionary:
	var section := HllItemSection.from_dict(old["gear"])
	return HllSaveCodec.plain_data(section.next_generation().to_dict())


func _final_index() -> int:
	return HllAgeRules.load_default().index_of(final_stage)


## The heirloom records of a finished chronicle added to those already inherited. When the
## list would pass `max_heirlooms`, the oldest are left out of it; they remain in the archive.
func _heirlooms(
	inherited: Array[Dictionary], book_data: Dictionary, memory: Dictionary, habits: Dictionary
) -> Array[Dictionary]:
	var out: Array[Dictionary] = inherited.duplicate(true)
	var ids: Array = (book_data["records"] as Dictionary).keys()
	ids.sort()
	for id: Variant in ids:
		var record: Dictionary = book_data["records"][id]
		var table: Dictionary = habits if record["table"] == "habits" else memory
		var entry: Dictionary = (table["entries"] as Dictionary).get(id, {})
		(
			out
			. append(
				{
					"id": String(id),
					"kind": record["kind"],
					"source": record["source"],
					"day": record["day"],
					"generation": record["generation"],
					"remembered": float(entry.get("strength", 0.0)) > 0.0,
				}
			)
		)
	while out.size() > mini(max_heirlooms, HllLegacy.MAX_HEIRLOOMS):
		out.pop_front()
	return out


static func _fresh_chronicle(generation: int) -> Dictionary:
	var fresh := HllMemoryBook.empty_dict()
	fresh["generation"] = generation
	return fresh


func _load(raw: Dictionary) -> void:
	var shape := HllSchema.validate(raw, _schema())
	if not shape.is_empty():
		problems.append(shape)
		return
	for ending in raw["endings"]:
		endings.append(StringName(ending as String))
	if endings.is_empty():
		problems.append("there must be at least one ending study")
	final_stage = StringName(raw["final_stage"] as String)
	var renamed := HllStageNames.from_old(final_stage)
	if renamed != &"":
		final_stage = renamed
	finale_flag = StringName(raw["finale_flag"] as String)
	var moves: Dictionary = raw["transfers"]
	keep_upgrades = bool(moves["upgrades"])
	if keep_upgrades:
		problems.append("transfers.upgrades must be false: only cosmetics carry (D259)")
	for flag in moves["world_flags"]:
		world_flags.append(StringName(flag as String))
	for kind in moves["item_kinds"]:
		item_kinds.append(StringName(kind as String))
	max_heirlooms = int(raw["max_heirlooms"])


static func _schema() -> Dictionary:
	var id_list := {
		"type": "array",
		"max": 64,
		"items": {"type": "string", "pattern": HllProgressData.ID_PATTERN},
	}
	return {
		"type": "dict",
		"required":
		["version", "endings", "final_stage", "finale_flag", "transfers", "max_heirlooms"],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1},
			"draft": {"type": "bool"},
			"note": {"type": "string", "max": 400},
			"endings": id_list,
			"final_stage": {"type": "string", "pattern": HllProgressData.ID_PATTERN},
			"finale_flag": {"type": "string", "pattern": HllProgressData.ID_PATTERN},
			"transfers":
			{
				"type": "dict",
				"strict": true,
				"required": ["upgrades", "world_flags", "item_kinds"],
				"fields":
				{"upgrades": {"type": "bool"}, "world_flags": id_list, "item_kinds": id_list},
			},
			"max_heirlooms": {"type": "int", "min": 0, "max": HllLegacy.MAX_HEIRLOOMS},
		},
	}
