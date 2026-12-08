class_name HllSave
extends RefCounted
## Save and load of a campaign (solo, or the host of a co-op game): the CampaignState,
## both memories and the item ledger, written at every morning.
##
## This is the campaign half of the save system. It is the host's and never holds a
## player's personal data (see HllPlayerData). The file format, versioning and
## migration are in HllSaveCodec; atomic writes, the backup and recovery are in
## HllSaveStore.

const PATH := "user://save_v1.json"
## The host of a co-op game writes here, so a solo save is never overwritten.
const COOP_PATH := "user://save_coop_v1.json"
## The version of the file format, see HllSaveCodec.
const VERSION := HllSaveCodec.CURRENT_VERSION

static var _store: HllSaveStore = HllSaveStore.new()


static func exists(path: String = PATH) -> bool:
	return HllSaveStore.exists(path)


## Removes the save and its backup.
static func delete(path: String = PATH) -> void:
	HllSaveStore.delete(path)


## Writes the campaign. `items` is saved when given (the ledger of the game's items) and
## `household` when given (needs, suspicion, powers and escape state; see HllHouseholdEngine)
## and `story` when given (the journal of HllStoryEngine).
## Returns OK, or why nothing was written; the previous save is untouched on failure.
static func save_game(
	campaign: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	path: String = PATH,
	items: HllItemLedger = null,
	household: HllHouseholdEngine = null,
	story: HllStoryJournal = null,
	progression: HllCampaignProgress = null,
	legacy: HllLegacy = null,
	chronicle: HllMemoryBook = null,
	sections: Dictionary = {},
	arena: HllBattleSections = null
) -> Error:
	var payload := payload_of(
		campaign,
		memory,
		habits,
		items,
		household,
		story,
		progression,
		legacy,
		chronicle,
		sections,
		arena
	)
	return write_payload(payload, path)


## Writes a payload built by `payload_of`. Returns OK, or why nothing was written.
static func write_payload(payload: Dictionary, path: String = PATH) -> Error:
	return _store.write(path, HllSaveCodec.KIND_CAMPAIGN, payload).error


## Returns {campaign, memory, habits, items, household, story, progression, legacy, chronicle,
## stages, social, gear, sections, arena} (stages, social and gear are the life sections as plain
## data; sections the world layer's, see HllWorldSections; arena the HllBattleSections of the
## battle wiring; items is the ledger's saved form, household the engine's, story an
## HllStoryJournal, progression an HllCampaignProgress, legacy an HllLegacy, chronicle an
## HllMemoryBook), or an
## empty dictionary when there is no usable save. `load_result` says why.
static func load_game(path: String = PATH) -> Dictionary:
	var loaded := load_result(path)
	if not loaded.ok():
		return {}
	return from_payload(loaded.payload)


## The full outcome of reading a save: its status, a message for the player, whether
## it was recovered from the backup and whether it was upgraded.
static func load_result(path: String = PATH) -> HllSaveCodec.Loaded:
	var loaded := _store.read(path, HllSaveCodec.KIND_CAMPAIGN)
	if loaded.ok():
		var problem := HllCampaignProgress.problem_with(loaded.payload["progression"])
		if not problem.is_empty():
			loaded.status = HllSaveCodec.Status.INVALID
			loaded.message = problem
			loaded.payload = {}
	return loaded


## When `household` is given its own ledger is saved as the items, so the two never disagree.
## The life sections are those of a new game; the game's own come from
## `HllGrowthFront.save_sections`.
static func payload_of(
	campaign: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	items: HllItemLedger = null,
	household: HllHouseholdEngine = null,
	story: HllStoryJournal = null,
	progression: HllCampaignProgress = null,
	legacy: HllLegacy = null,
	chronicle: HllMemoryBook = null,
	sections: Dictionary = {},
	arena: HllBattleSections = null
) -> Dictionary:
	if household != null:
		items = household.ledger
	var payload := {
		"campaign": campaign.to_dict(),
		"memory": memory.to_dict(),
		"habits": habits.to_dict(),
		"items": items.to_dict() if items != null else {"items": {}},
		"household": household.to_dict() if household != null else HllHouseholdEngine.fresh_save(),
		"story": story.to_dict() if story != null else HllStoryJournal.new().to_dict(),
		"progression":
		progression.to_dict() if progression != null else HllCampaignProgress.empty_dict(),
		"legacy": legacy.to_dict() if legacy != null else HllLegacy.empty_dict(),
		"chronicle": chronicle.to_dict() if chronicle != null else HllMemoryBook.empty_dict(),
	}
	# The sections of the life and world layers given by name, the battle wiring's from `arena`,
	# and the defaults of every section not given.
	payload.merge(HllLifeFront.empty_state())
	payload.merge(sections, true)
	if arena != null:
		arena.put_in(payload)
	HllBattleSections.add_defaults(payload)
	return HllWorldSections.fill(payload)


## Builds the live objects from a payload that passed the schema.
static func from_payload(payload: Dictionary) -> Dictionary:
	var campaign := CampaignState.from_dict(payload["campaign"])
	var fixed: Dictionary = {}
	for key: Variant in campaign.qualities:
		fixed[StringName(key)] = campaign.qualities[key]
	campaign.qualities = fixed
	var memory := HllMemory.from_dict(payload["memory"])
	var habits := HllMemory.from_dict(payload["habits"], HllLoopRules.habit_config())
	var live := {
		"campaign": campaign,
		"memory": memory,
		"habits": habits,
		"items": payload["items"],
		"household": payload["household"],
		"story": HllStoryJournal.from_dict(payload["story"]),
		"progression": HllCampaignProgress.from_dict(payload["progression"]),
		"legacy": HllLegacy.from_dict(payload["legacy"]),
		"chronicle":
		HllMemoryBook.from_dict(
			payload["chronicle"], HllMemoryRules.load_default(), memory, habits
		),
		"stages": payload["stages"],
		"social": payload["social"],
		"gear": payload["gear"],
		"sections": HllWorldSections.of_payload(payload),
	}
	live["arena"] = HllBattleSections.from_payload(payload)
	return live
