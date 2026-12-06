extends GdUnitTestSuite
## HllSave, the campaign save the game calls, and a full day cycle through a save.

const PATH := "user://test_facade/save.json"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	HllSave.delete(PATH)


func after_test() -> void:
	HllSave.delete(PATH)


func _kinds() -> Array[HllItemLedger.Kind]:
	var toy := HllItemLedger.Kind.new()
	toy.id = &"toy"
	var cookie := HllItemLedger.Kind.new()
	cookie.id = &"cookie"
	cookie.consumable = true
	cookie.use_effects = [{"quality": &"cookies_eaten", "op": "add", "value": 1}]
	return [toy, cookie]


func _ledger() -> HllItemLedger:
	var ledger := HllItemLedger.new()
	for kind in _kinds():
		ledger.define_kind(kind)
	ledger.add_spot(&"hall")
	ledger.add_spot(&"crib")
	ledger.add_actor(&"ana")
	ledger.add_item(&"bear", &"toy", &"hall")
	ledger.add_item(&"biscuit", &"cookie", &"hall")
	return ledger


func test_save_and_load_keep_state_memory_and_items() -> void:
	var state := HllSaveSamples.campaign()
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"bear", 0.0, &"a")
	(
		assert_int(
			HllSave.save_game(
				state, HllSaveSamples.memory(state), HllSaveSamples.habits(state), PATH, ledger
			)
		)
		. is_equal(OK)
	)
	var loaded := HllSave.load_game(PATH)
	var back: CampaignState = loaded["campaign"]
	assert_int(back.day_index).is_equal(6)
	assert_float(float(back.get_q(&"suspicion"))).is_equal(42.5)
	assert_bool(back.has_flag(&"vase_broken")).is_true()
	assert_int(back.journal.size()).is_equal(2)
	var restored := _ledger()
	assert_str(restored.restore(loaded["items"])).is_empty()
	assert_str(String(restored.holder_of(&"bear"))).is_equal("ana")


func test_a_save_without_items_loads_with_an_empty_ledger() -> void:
	var state := HllSaveSamples.campaign()
	HllSave.save_game(state, HllSaveSamples.memory(state), HllSaveSamples.habits(state), PATH)
	assert_dict(HllSave.load_game(PATH)["items"]).is_equal({"items": {}})


func test_the_load_result_explains_a_save_that_did_not_load() -> void:
	assert_int(HllSave.load_result(PATH).status).is_equal(HllSaveCodec.Status.MISSING)
	HllSaveSamples.write_bytes(PATH, "garbage".to_utf8_buffer())
	var result := HllSave.load_result(PATH)
	assert_int(result.status).is_equal(HllSaveCodec.Status.CORRUPT)
	assert_str(result.message).is_not_empty()
	assert_bool(HllSave.load_game(PATH).is_empty()).is_true()


func test_a_save_written_by_the_first_version_still_loads() -> void:
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.legacy_v1_bytes())
	var result := HllSave.load_result(PATH)
	assert_bool(result.ok()).is_true()
	assert_bool(result.migrated).is_true()
	var loaded := HllSave.load_game(PATH)
	assert_int((loaded["campaign"] as CampaignState).day_index).is_equal(6)
	# The next save upgrades the file and keeps the old one as the backup.
	var state: CampaignState = loaded["campaign"]
	HllSave.save_game(state, loaded["memory"], loaded["habits"], PATH)
	assert_bool(HllSave.load_result(PATH).migrated).is_false()
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.BACKUP_SUFFIX)).is_true()


func test_the_host_save_holds_no_personal_player_data() -> void:
	var payload := HllSaveSamples.payload()
	(
		assert_array(payload.keys())
		. contains_exactly_in_any_order(
			[
				"campaign",
				"memory",
				"habits",
				"items",
				"household",
				"story",
				"progression",
				"legacy",
				"chronicle",
				"stages",
				"social",
				"gear",
				"variety",
				"world",
				"reputation",
				"sequences",
				"bosses",
				"effects",
			]
		)
	)
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.encode_player())
	assert_bool(HllSave.load_game(PATH).is_empty()).is_true()
	assert_int(HllSave.load_result(PATH).status).is_equal(HllSaveCodec.Status.WRONG_KIND)


# --- one full cycle ----------------------------------------------------------


## A household flag and a carried item go through every phase, a save, a reload and
## the next day.
func test_a_flag_and_a_carried_item_survive_a_full_cycle_and_a_save() -> void:
	var state := CampaignState.new()
	var memory := HllMemory.new()
	var habits := HllMemory.new(HllLoopRules.habit_config())
	var ledger := _ledger()
	var machine := HllPhaseMachine.new()
	machine.start(state.day_index)
	assert_bool(ledger.pick_up(&"ana", &"bear", 5.0, &"day-1").ok()).is_true()
	state.set_q(&"vase_broken", true)
	var phases: Array[int] = [machine.phase]
	for i in 4:
		assert_bool(machine.advance().applied()).is_true()
		phases.append(machine.phase)
		assert_bool(state.has_flag(&"vase_broken")).is_true()
		assert_str(String(ledger.holder_of(&"bear"))).is_equal("ana")
	assert_array(phases).is_equal(
		[Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN, Phase.Id.RESULT]
	)
	# The result phase writes the save, as the game does each morning.
	state.day_index += 1
	assert_int(HllSave.save_game(state, memory, habits, PATH, ledger)).is_equal(OK)
	assert_bool(machine.advance().applied()).is_true()
	assert_int(machine.phase).is_equal(Phase.Id.DAY)
	# A new process: load everything and carry on.
	var loaded := HllSave.load_game(PATH)
	var back: CampaignState = loaded["campaign"]
	var ledger_back := _ledger()
	assert_str(ledger_back.restore(loaded["items"])).is_empty()
	assert_bool(back.has_flag(&"vase_broken")).is_true()
	assert_int(back.day_index).is_equal(1)
	assert_str(String(ledger_back.holder_of(&"bear"))).is_equal("ana")
	var next_machine := HllPhaseMachine.new()
	assert_bool(next_machine.start(back.day_index).applied()).is_true()
	assert_int(next_machine.day).is_equal(1)
	assert_array(ledger_back.check_invariants()).is_empty()


func test_an_item_used_up_in_the_night_stays_gone_after_a_reload() -> void:
	var state := CampaignState.new()
	var ledger := _ledger()
	ledger.pick_up(&"ana", &"biscuit", 0.0, &"p")
	var used := ledger.use(&"ana", &"biscuit", 0.0, Phase.Id.NIGHT, &"u")
	HllStorylet.apply_effects(used.effects, state)
	assert_int(int(state.get_q(&"cookies_eaten"))).is_equal(1)
	HllSave.save_game(
		state, HllMemory.new(), HllMemory.new(HllLoopRules.habit_config()), PATH, ledger
	)
	var loaded := HllSave.load_game(PATH)
	var back := _ledger()
	back.restore(loaded["items"])
	assert_bool(back.is_gone(&"biscuit")).is_true()
	assert_int(back.pick_up(&"ana", &"biscuit", 0.0, &"again").code).is_equal(
		HllItemLedger.Code.NOT_AVAILABLE
	)
	assert_int(int((loaded["campaign"] as CampaignState).get_q(&"cookies_eaten"))).is_equal(1)
