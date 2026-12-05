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
	story: HllStoryJournal = null
) -> Error:
	var payload := payload_of(campaign, memory, habits, items, household, story)
	var written := _store.write(path, HllSaveCodec.KIND_CAMPAIGN, payload)
	return written.error


## Returns {campaign, memory, habits, items, household, story} (items is the ledger's saved
## form, household the engine's, story an HllStoryJournal), or an
## empty dictionary when there is no usable save. `load_result` says why.
static func load_game(path: String = PATH) -> Dictionary:
	var loaded := load_result(path)
	if not loaded.ok():
		return {}
	return from_payload(loaded.payload)


## The full outcome of reading a save: its status, a message for the player, whether
## it was recovered from the backup and whether it was upgraded.
static func load_result(path: String = PATH) -> HllSaveCodec.Loaded:
	return _store.read(path, HllSaveCodec.KIND_CAMPAIGN)


## When `household` is given its own ledger is saved as the items, so the two never disagree.
static func payload_of(
	campaign: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	items: HllItemLedger = null,
	household: HllHouseholdEngine = null,
	story: HllStoryJournal = null
) -> Dictionary:
	if household != null:
		items = household.ledger
	return {
		"campaign": campaign.to_dict(),
		"memory": memory.to_dict(),
		"habits": habits.to_dict(),
		"items": items.to_dict() if items != null else {"items": {}},
		"household": household.to_dict() if household != null else HllHouseholdEngine.fresh_save(),
		"story": story.to_dict() if story != null else HllStoryJournal.new().to_dict(),
	}


## Builds the live objects from a payload that passed the schema.
static func from_payload(payload: Dictionary) -> Dictionary:
	var campaign := CampaignState.from_dict(payload["campaign"])
	var fixed: Dictionary = {}
	for key: Variant in campaign.qualities:
		fixed[StringName(key)] = campaign.qualities[key]
	campaign.qualities = fixed
	return {
		"campaign": campaign,
		"memory": HllMemory.from_dict(payload["memory"]),
		"habits": HllMemory.from_dict(payload["habits"], HllLoopRules.habit_config()),
		"items": payload["items"],
		"household": payload["household"],
		"story": HllStoryJournal.from_dict(payload["story"]),
	}
