class_name HllPlayerData
extends RefCounted
## One player's personal data: the name and character look they play with and the
## cosmetics they have unlocked. It lives on that player's own machine, in its own file, and is
## never part of the host's campaign save. A host only ever sees what a player
## chooses to present in the lobby; unlocks are not sent.

const PATH: String = "user://player_v1.json"
const DEFAULT_NAME: String = "Baby"
const MAX_NAME_LENGTH: int = 24
const MAX_COLOR: int = 15
const MAX_UNLOCKS: int = 256

var display_name: String = DEFAULT_NAME
## The character, as part ids and colour indices (see HllLook). It may name parts this
## build does not have; the composer repairs those when it draws.
var look: HllLook = HllLook.default_look()
var unlocked: Array[StringName] = []


## Unlocks `id` once. Returns false for an id that is not valid or when it is already
## unlocked or the list is full.
func unlock(id: StringName) -> bool:
	var pattern := RegEx.create_from_string(HllSaveCodec.ID_PATTERN)
	if pattern.search(String(id)) == null or unlocked.has(id) or unlocked.size() >= MAX_UNLOCKS:
		return false
	unlocked.append(id)
	return true


func is_unlocked(id: StringName) -> bool:
	return unlocked.has(id)


func to_dict() -> Dictionary:
	return {
		"name": display_name,
		"look": look.to_wire(),
		"unlocked": unlocked.duplicate(),
	}


## Builds player data from a dictionary that passed the player schema.
static func from_dict(data: Dictionary) -> HllPlayerData:
	var player := HllPlayerData.new()
	player.display_name = String(data["name"])
	var restored := HllLook.restore(data["look"])
	if restored != null:
		player.look = restored
	for id: Variant in data["unlocked"]:
		player.unlocked.append(StringName(id))
	return player


## Saves to the player's own file. Returns OK or why nothing was written.
func save(path: String = PATH) -> Error:
	var store := HllSaveStore.new()
	return store.write(path, HllSaveCodec.KIND_PLAYER, to_dict()).error


## Loads the player's file. When there is none, or it is unusable, returns a new
## default player; `loaded.status` of `load_result` says which.
static func load_or_default(path: String = PATH) -> HllPlayerData:
	var loaded := load_result(path)
	return from_dict(loaded.payload) if loaded.ok() else HllPlayerData.new()


static func load_result(path: String = PATH) -> HllSaveCodec.Loaded:
	return HllSaveStore.new().read(path, HllSaveCodec.KIND_PLAYER)
