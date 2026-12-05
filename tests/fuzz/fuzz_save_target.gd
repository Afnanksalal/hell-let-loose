class_name HllFuzzSaveTarget
extends RefCounted
## What the save fuzz suite attacks. Retarget the save fuzzing by editing this file only:
## the suite itself knows nothing about HllSave.
##
## Contract used by tests/fuzz/test_fuzz_save.gd:
##   valid_documents()  well-formed save files, written by the real save code
##   load_bytes(bytes)  put `bytes` where the loader reads them, run the loader, return its result
##   problem_with(res)  "" when the result is acceptable, otherwise what is wrong with it
##   cleanup()          remove files the target wrote

const PATH: String = "user://fuzz_save.json"


static func valid_documents() -> Array[PackedByteArray]:
	var docs: Array[PackedByteArray] = []
	var empty := CampaignState.new()
	docs.append(_written(empty, HllMemory.new(), HllMemory.new(HllLoopRules.habit_config())))
	var campaign := CampaignState.new()
	campaign.rng_seed = 99
	campaign.day_index = 7
	campaign.set_q(&"suspicion", 42.0)
	campaign.set_q(&"vase_broken", true)
	campaign.set_q(&"night_enemy", &"haunted_mobile")
	campaign.log_event(&"storylet", &"day_vase_wobble", {"choice": 1})
	campaign.log_event(&"battle", &"haunted_mobile")
	var memory := HllMemory.new()
	memory.learn(&"binky_blast", campaign, 0.7)
	memory.learn(&"sock_slam", campaign, 0.4)
	var habits := HllMemory.new(HllLoopRules.habit_config())
	habits.learn(&"dog", campaign, 0.6)
	docs.append(_written(campaign, memory, habits))
	return docs


## Writes the bytes to the save path and loads them. Returns whatever the loader returns.
static func load_bytes(bytes: PackedByteArray) -> Variant:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return null
	file.store_buffer(bytes)
	file.close()
	return HllSave.load_game(PATH)


## A loader must answer with an empty dictionary (nothing usable) or a complete set of
## typed, internally consistent objects. Anything else would reach game code.
static func problem_with(result: Variant) -> String:
	if not result is Dictionary:
		return "loader returned %s instead of a Dictionary" % type_string(typeof(result))
	var loaded: Dictionary = result
	if loaded.is_empty():
		return ""
	var campaign: Variant = loaded.get("campaign")
	if not campaign is CampaignState:
		return "campaign is not a CampaignState"
	var state: CampaignState = campaign
	for key: Variant in state.qualities:
		if not key is StringName:
			return "quality key %s is %s, not StringName" % [key, type_string(typeof(key))]
	for entry: Variant in state.journal:
		if not entry is Dictionary:
			return "journal entry is not a Dictionary"
	if state.day_index < 0:
		return "negative day_index %d" % state.day_index
	for name in ["memory", "habits"]:
		var memory: Variant = loaded.get(name)
		if not memory is HllMemory:
			return "%s is not an HllMemory" % name
		for id: Variant in memory.entries:
			var strength: float = float(memory.entries[id].get("strength", 0.0))
			if is_nan(strength) or strength < 0.0 or strength > 1.0:
				return "%s entry %s has strength %s outside 0..1" % [name, id, strength]
	return ""


static func cleanup() -> void:
	HllSave.delete(PATH)


static func _written(
	campaign: CampaignState, memory: HllMemory, habits: HllMemory
) -> PackedByteArray:
	HllSave.save_game(campaign, memory, habits, PATH)
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(PATH)
	HllSave.delete(PATH)
	return bytes
