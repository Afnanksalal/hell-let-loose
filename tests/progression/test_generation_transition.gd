extends GdUnitTestSuite
## The generation change: archive, verify, then commit; the previous generation can always
## be restored; a failure at any step leaves the save as it was.

const PATH := "user://test_generation.json"
const ENDING: StringName = &"the_blob"

var transition: HllGenerationTransition
var store: HllSaveStore


func before_test() -> void:
	store = HllSaveStore.new()
	transition = HllGenerationTransition.new(store)
	_cleanup()


func after_test() -> void:
	_cleanup()


func _cleanup() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 2))


func _save_finished() -> Dictionary:
	var payload := HllProgressionSamples.finished_payload()
	assert_bool(store.write(PATH, HllSaveCodec.KIND_CAMPAIGN, payload).ok()).is_true()
	return payload


func _saved() -> HllSaveCodec.Loaded:
	return store.read(PATH, HllSaveCodec.KIND_CAMPAIGN)


func test_the_shipped_contract_is_valid() -> void:
	var inheritance := HllInheritance.load_default()
	assert_array(inheritance.problems).is_empty()
	assert_bool(inheritance.has_ending(&"the_blob")).is_true()
	assert_bool(inheritance.has_ending(&"nothing")).is_false()


func test_the_contract_refuses_upgrades_that_carry() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(HllInheritance.PATH))
	assert_bool(raw["transfers"]["upgrades"]).is_false()
	assert_bool(HllInheritance.load_default().keep_upgrades).is_false()
	raw["transfers"]["upgrades"] = true
	var wide := HllInheritance.from_dict(raw)
	assert_bool(wide.is_valid()).is_false()
	assert_str(wide.problems[0]).contains("only cosmetics carry")


func test_the_next_household_is_fresh_and_for_the_same_babies() -> void:
	var payload := HllProgressionSamples.finished_payload()
	var babies: Array = ["bo", "ana"]
	payload["household"] = HllHouseholdEngine.fresh_save([&"bo", &"ana"])
	var next := HllInheritance.load_default().next_payload(
		payload,
		ENDING,
		{"generation": 1, "file": "x", "digest": "d", "ending": "the_blob", "day": 9}
	)
	var names: Array = next["household"]["babies"]
	names.sort()
	babies.sort()
	assert_array(names).is_equal(babies)
	assert_int(int(next["household"]["seed"])).is_equal(0)


func test_a_finished_game_moves_to_the_next_generation_with_an_archive() -> void:
	var payload := _save_finished()
	var digest := transition.digest_of(payload)
	var result := transition.begin(PATH, payload, ENDING)
	assert_bool(result.ok()).is_true()
	assert_int(result.status).is_equal(HllGenerationTransition.Status.COMMITTED)
	var next: Dictionary = result.payload
	assert_int(next["legacy"]["generation"]).is_equal(2)
	assert_int(next["campaign"]["day_index"]).is_equal(0)
	assert_bool(FileAccess.file_exists(result.archive_path)).is_true()
	var entry: Dictionary = next["legacy"]["archives"][0]
	assert_str(entry["digest"]).is_equal(digest)
	assert_str(entry["ending"]).is_equal("the_blob")
	assert_int(entry["generation"]).is_equal(1)
	assert_str(entry["file"]).is_equal(PATH.get_file() + ".gen1.archive")


func test_what_transfers_what_archives_and_what_starts_fresh() -> void:
	var payload := _save_finished()
	var next: Dictionary = transition.begin(PATH, payload, ENDING).payload
	assert_bool(next["campaign"]["qualities"].has("dog_friend")).is_true()
	assert_bool(next["campaign"]["qualities"].has("suspicion")).is_false()
	assert_bool(next["campaign"]["qualities"].has("cosmetic_hat_party")).is_false()
	# D259: only cosmetics carry, so the upgrade the finished game owned is reset.
	assert_array(next["progression"]["upgrades"]).is_empty()
	assert_dict(next["progression"]["balances"]).is_equal({"nightmare_essence": 0, "toy_parts": 0})
	assert_array(next["progression"]["claimed"]).is_empty()
	assert_dict(next["memory"]["entries"]).is_empty()
	assert_dict(next["habits"]["entries"]).is_empty()
	assert_array(next["campaign"]["journal"]).is_empty()
	_assert_fresh_items(next)
	assert_dict(next["chronicle"]["records"]).is_empty()
	assert_int(next["chronicle"]["generation"]).is_equal(2)
	assert_dict(next["legacy"]["stages"]).is_empty()
	var heirlooms: Array = next["legacy"]["heirlooms"]
	assert_int(heirlooms.size()).is_equal(2)
	assert_str(heirlooms[0]["id"]).is_equal("friend_biscuit")
	assert_bool(heirlooms[0]["remembered"]).is_true()


func test_the_next_save_is_valid_and_loads_through_the_facade() -> void:
	_save_finished()
	(
		assert_bool(transition.begin(PATH, HllProgressionSamples.finished_payload(), ENDING).ok())
		. is_true()
	)
	var loaded := HllSave.load_game(PATH)
	assert_bool(loaded.is_empty()).is_false()
	assert_int((loaded["legacy"] as HllLegacy).generation).is_equal(2)
	(
		assert_bool((loaded["progression"] as HllCampaignProgress).owns_upgrade(&"wagon_hitch"))
		. is_false()
	)


func test_the_new_generation_cannot_be_paid_an_old_reward_id() -> void:
	_save_finished()
	var next: Dictionary = (
		transition.begin(PATH, HllProgressionSamples.finished_payload(), ENDING).payload
	)
	var progress := HllCampaignProgress.from_dict(next["progression"])
	var host := HllProgressHost.new(progress, 2)
	assert_bool(host.report_outcome(&"night_battle", &"won", 1, 1, [&"ana"]).ok()).is_true()
	assert_str(String(next["legacy"]["archives"][0]["file"])).is_not_empty()


func test_the_transition_is_deterministic() -> void:
	_save_finished()
	var first := transition.begin(PATH, HllProgressionSamples.finished_payload(), ENDING).payload
	_cleanup()
	_save_finished()
	var second := transition.begin(PATH, HllProgressionSamples.finished_payload(), ENDING).payload
	assert_dict(second).is_equal(first)


func test_personal_files_are_never_opened_or_changed() -> void:
	var personal := HllPersonalProgress.new()
	personal.apply_notice({"reward_id": "g1_d1_night_battle_a1", "grants": {"stickers": 4}})
	personal.save("user://test_generation_personal.json")
	var bytes := FileAccess.get_file_as_bytes("user://test_generation_personal.json")
	_save_finished()
	transition.begin(PATH, HllProgressionSamples.finished_payload(), ENDING)
	assert_array(FileAccess.get_file_as_bytes("user://test_generation_personal.json")).is_equal(
		bytes
	)
	HllSaveStore.delete("user://test_generation_personal.json")


func test_it_refuses_before_the_finale_and_changes_nothing() -> void:
	var payload := HllProgressionSamples.finished_payload()
	payload["campaign"] = HllSaveSamples.campaign().to_dict()
	store.write(PATH, HllSaveCodec.KIND_CAMPAIGN, payload)
	var before := FileAccess.get_file_as_bytes(PATH)
	var result := transition.begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.NOT_READY)
	assert_array(FileAccess.get_file_as_bytes(PATH)).is_equal(before)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_false()


func test_it_refuses_while_nobody_is_an_adult() -> void:
	var payload := HllProgressionSamples.finished_payload()
	var legacy := HllLegacy.new()
	legacy.register_actor(&"ana", 0)
	payload["legacy"] = legacy.to_dict()
	var result := transition.begin(PATH, payload, ENDING)
	assert_int(result.status).is_equal(HllGenerationTransition.Status.NOT_READY)
	assert_str(result.message).is_equal("no character has reached adult")


func test_an_unknown_ending_and_an_invalid_payload_are_refused() -> void:
	_save_finished()
	(
		assert_int(transition.begin(PATH, HllProgressionSamples.finished_payload(), &"nope").status)
		. is_equal(HllGenerationTransition.Status.UNKNOWN_ENDING)
	)
	var broken := HllProgressionSamples.finished_payload()
	broken["progression"]["balances"]["toy_parts"] = -5
	assert_int(transition.begin(PATH, broken, ENDING).status).is_equal(
		HllGenerationTransition.Status.INVALID_PAYLOAD
	)
	assert_bool(FileAccess.file_exists(HllGenerationTransition.archive_path(PATH, 1))).is_false()


## The items are those of a new household for the same babies, and no old item carries (D260).
func _assert_fresh_items(payload: Dictionary) -> void:
	var babies: Array[StringName] = []
	for name: String in payload["household"]["babies"]:
		babies.append(StringName(name))
	var fresh: HllItemLedger = HllHouseItems.build(babies)["ledger"]
	assert_dict(payload["items"]).is_equal(HllSaveCodec.plain_data(fresh.to_dict()))
