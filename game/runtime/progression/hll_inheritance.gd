class_name HllInheritance
extends RefCounted
## The contract for a generation change, as data (game/data/aging/inheritance.json, D087):
## what transfers, what is archived and what starts fresh. `next_payload` builds the next
## generation's campaign payload from the finished one. It is pure and deterministic: the
## same payload and ending always give the same result, and it never changes its input.
##
## Transfers: personal files (never opened here), equipment upgrades, the listed world
## flags and the listed item kinds. Archives: the whole finished save (see
## HllGenerationTransition) and its chronicle, kept as heirlooms. Starts fresh: day count,
## journal, story progress, household needs, memories, habits, resource balances and paid
## reward ids.

const PATH: String = "res://game/data/aging/inheritance.json"

var problems: Array[String] = []
var endings: Array[StringName] = []
var final_stage: StringName = &""
var finale_flag: StringName = &""
var keep_upgrades: bool = true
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
		"household": HllHouseholdEngine.fresh_save(),
		"story": HllStoryJournal.new().to_dict(),
		"progression": progress.to_dict(),
		"legacy": new_legacy.to_dict(),
		"chronicle": _fresh_chronicle(next_generation),
	}
	# The world layer (D210): the novelty history and the world carry on, the reputation starts.
	next.merge(HllWorldSections.next_generation(old))
	return next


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
	finale_flag = StringName(raw["finale_flag"] as String)
	var moves: Dictionary = raw["transfers"]
	keep_upgrades = bool(moves["upgrades"])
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
