class_name HllSaveSamples
extends RefCounted
## Sample saves for the save tests.


static func campaign() -> CampaignState:
	var state := CampaignState.new()
	state.rng_seed = 4000000123
	state.day_index = 6
	state.set_q(&"suspicion", 42.5)
	state.set_q(&"clue_count", 3)
	state.set_q(&"vase_broken", true)
	state.set_q(&"night_enemy", &"haunted_mobile")
	state.set_q(&"nickname", "Binky")
	state.log_event(&"storylet", &"day_vase_wobble", {"phase": 0})
	state.log_event(&"choice", &"day_vase_wobble", {"index": 1, "label": "Blame the dog"})
	return state


static func memory(state: CampaignState) -> HllMemory:
	var memory := HllMemory.new()
	memory.learn(&"binky_blast", state, 0.7)
	memory.learn(&"nap_shield", state, 0.35)
	return memory


static func habits(state: CampaignState) -> HllMemory:
	var habits := HllMemory.new(HllLoopRules.habit_config())
	habits.learn(&"dog", state, 0.6)
	return habits


static func payload() -> Dictionary:
	var state := campaign()
	return HllSave.payload_of(state, memory(state), habits(state))


static func encode_campaign() -> PackedByteArray:
	var encoded := HllSaveCodec.new().encode(HllSaveCodec.KIND_CAMPAIGN, payload())
	assert(encoded.ok())
	return encoded.text.to_utf8_buffer()


static func player() -> HllPlayerData:
	var data := HllPlayerData.new()
	data.display_name = "Ana"
	data.look = (
		HllLook
		. default_look()
		. with_part(&"outfit", &"outfit_pajamas")
		. with_part(&"hair", &"hair_tuft_2")
		. with_part(&"headwear", &"hat_bow")
		. with_color(&"clothing", 3)
		. with_color(&"skin", 3)
		. with_color(&"hair", 2)
	)
	data.unlock(&"hat_party")
	data.unlock(&"sock_stripe")
	return data


static func encode_player() -> PackedByteArray:
	var encoded := HllSaveCodec.new().encode(HllSaveCodec.KIND_PLAYER, player().to_dict())
	assert(encoded.ok())
	return encoded.text.to_utf8_buffer()


## A save as the first version of the game wrote it: no envelope, no items.
static func legacy_v1_bytes() -> PackedByteArray:
	var body := payload()
	body.erase("items")
	body["version"] = 1
	return JSON.stringify(HllSaveCodec.plain_data(body)).to_utf8_buffer()


## An envelope around `body` text, with a correct checksum unless `sum` is given.
static func envelope(
	kind: String, body: String, version: int = HllSaveCodec.CURRENT_VERSION, sum: String = ""
) -> PackedByteArray:
	var data := {
		"format": HllSaveCodec.FORMAT,
		"version": version,
		"kind": kind,
		"sha256": sum if not sum.is_empty() else body.sha256_text(),
		"payload": body,
	}
	return JSON.stringify(data).to_utf8_buffer()


static func write_bytes(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


static func read_bytes(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)
