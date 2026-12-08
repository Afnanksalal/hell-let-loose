class_name HllProgressionSamples
extends RefCounted
## A campaign at the end of its first generation, for the generation and save tests.


## The payload of a campaign whose finale is done and whose character is an adult.
static func finished_payload() -> Dictionary:
	var rules := HllMemoryRules.load_default()
	var state := HllSaveSamples.campaign()
	state.set_q(&"finale_complete", true)
	state.set_q(&"dog_friend", true)
	state.set_q(&"cosmetic_hat_party", true)
	var memory := HllSaveSamples.memory(state)
	var habits := HllSaveSamples.habits(state)
	var book := HllMemoryBook.new(rules, memory, habits)
	book.ingest(
		HllMemoryEvents.from_journal_entry(
			{"day": 2, "kind": "choice", "id": "day_vase_wobble", "data": {"index": 1}}, 1
		),
		state
	)
	book.ingest(HllMemoryEvents.from_friendship(&"biscuit", 3, 1), state)
	var progress := HllCampaignProgress.new()
	for day in 4:
		progress.award(
			HllProgressData.make_reward_id(1, day + 1, &"night_battle", 1),
			&"night_battle",
			&"won",
			[&"ana"]
		)
	progress.buy_upgrade(&"wagon_hitch")
	var legacy := HllLegacy.new()
	legacy.register_actor(&"ana", 0)
	legacy.stages[&"ana"] = {"stage": 4, "since_day": 5}
	var payload := HllSave.payload_of(
		state, memory, habits, null, null, null, progress, legacy, book
	)
	payload["items"] = {"items": {"photo_1": {"kind": "photo", "place": "crib"}}}
	return payload


static func plain(payload: Dictionary) -> Dictionary:
	return HllSaveCodec.plain_data(payload) as Dictionary
