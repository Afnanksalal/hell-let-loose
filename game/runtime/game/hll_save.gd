class_name HllSave
extends RefCounted
## Save and load of a campaign (solo, or the host of a co-op game): the CampaignState
## plus both memories, written as JSON at every morning.

const PATH := "user://save_v1.json"
## The host of a co-op game writes here, so a solo save is never overwritten.
const COOP_PATH := "user://save_coop_v1.json"
const VERSION := 1


static func exists(path: String = PATH) -> bool:
	return FileAccess.file_exists(path)


static func delete(path: String = PATH) -> void:
	if exists(path):
		DirAccess.remove_absolute(path)


static func save_game(
	campaign: CampaignState, memory: HllMemory, habits: HllMemory, path: String = PATH
) -> Error:
	var data := {
		"version": VERSION,
		"campaign": campaign.to_dict(),
		"memory": memory.to_dict(),
		"habits": habits.to_dict(),
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(_plain(data)))
	return OK


## Returns {campaign, memory, habits}, or an empty dictionary when there is no
## usable save.
static func load_game(path: String = PATH) -> Dictionary:
	if not exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or int(parsed.get("version", 0)) != VERSION:
		return {}
	var clean: Dictionary = _revive(parsed)
	var campaign := CampaignState.from_dict(clean.get("campaign", {}))
	var fixed: Dictionary = {}
	for key: Variant in campaign.qualities:
		fixed[StringName(key)] = campaign.qualities[key]
	campaign.qualities = fixed
	return {
		"campaign": campaign,
		"memory": HllMemory.from_dict(clean.get("memory", {})),
		"habits": HllMemory.from_dict(clean.get("habits", {}), HllLoopRules.habit_config()),
	}


## JSON cannot hold StringNames. Everything becomes plain strings and numbers.
static func _plain(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[str(key)] = _plain(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(_plain(item))
		return list
	if value is StringName:
		return String(value)
	return value


## JSON returns every number as a float. Whole numbers go back to int.
static func _revive(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = _revive(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(_revive(item))
		return list
	if value is float and is_equal_approx(value, roundf(value)) and absf(value) < 1.0e9:
		return int(value)
	return value
