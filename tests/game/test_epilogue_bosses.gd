extends GdUnitTestSuite
## The bosses of the epilogue cast (D240): the cast names the bosses the battle record shows
## the party beat, and the epilogue tells a beat for each.

const BABY: StringName = &"ana"
const PATH := "user://test_epilogue_bosses.json"
const SOCK: StringName = &"mismatched_sock_monster"
const WRAITH: StringName = &"vacuum_wraith"


func after_test() -> void:
	HllSaveStore.delete(PATH)
	HllSaveStore.delete(HllGenerationTransition.archive_path(PATH, 1))


func _record(wins: Array[StringName], losses: Array[StringName] = []) -> HllBossMemory:
	var memory := HllBossMemory.new()
	for id in wins:
		memory.record_fight(id, true, 5)
	for id in losses:
		memory.record_fight(id, false, 9)
	return memory


func _names(bosses: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for boss in bosses:
		out.append(String(boss["name"]))
	return out


func test_the_cast_names_the_bosses_that_were_beaten_in_id_order() -> void:
	var wins: Array[StringName] = [WRAITH, SOCK, &"bathtime_kraken"]
	var bosses := HllEndingBosses.of(_record(wins))
	assert_array(_names(bosses)).is_equal(
		["The Bathtime Kraken", "Mismatched Sock Monster", "The Vacuum Wraith"]
	)
	(
		assert_array(bosses.map(func(b: Dictionary) -> String: return String(b["id"])))
		. is_equal(["bathtime_kraken", "mismatched_sock_monster", "vacuum_wraith"])
	)


func test_a_boss_the_party_only_lost_to_is_not_in_the_cast() -> void:
	var wins: Array[StringName] = [WRAITH]
	var losses: Array[StringName] = [SOCK]
	assert_array(_names(HllEndingBosses.of(_record(wins, losses)))).is_equal(["The Vacuum Wraith"])
	# A boss fought twice is one boss, and a later loss does not undo the earlier win.
	var memory := _record(wins)
	memory.record_fight(WRAITH, false, 7)
	assert_array(_names(HllEndingBosses.of(memory))).is_equal(["The Vacuum Wraith"])


func test_a_generated_monster_is_told_as_the_spare_parts_monster() -> void:
	var wins: Array[StringName] = [&"generated"]
	assert_array(_names(HllEndingBosses.of(_record(wins)))).is_equal(["The Spare Parts Monster"])
	var losses: Array[StringName] = [&"generated"]
	assert_array(HllEndingBosses.of(_record([] as Array[StringName], losses))).is_empty()


func test_no_record_an_empty_record_and_unknown_ids_give_no_bosses() -> void:
	assert_array(HllEndingBosses.of(null)).is_empty()
	assert_array(HllEndingBosses.of(HllBossMemory.new())).is_empty()
	var wins: Array[StringName] = [&"not_a_boss", &"Bad Key!"]
	assert_array(HllEndingBosses.of(_record(wins))).is_empty()
	assert_str(HllEndingBosses.name_of(&"not_a_boss")).is_empty()


func test_every_shipped_boss_has_a_name_the_epilogue_can_print() -> void:
	for id in HllBossData.boss_ids():
		var name := HllEndingBosses.name_of(id)
		assert_str(name).is_not_empty()
		assert_str(HllEndingCast.name_problem(name)).is_empty()


func test_the_world_front_casts_the_bosses_of_the_battle_record() -> void:
	var campaign := CampaignState.new()
	campaign.rng_seed = 5
	var front := HllWorldFront.new()
	front.begin(campaign, HllVariety.new())
	var party := [{"id": BABY, "name": "Ana"}]
	var wins: Array[StringName] = [WRAITH]
	var cast := front.cast(party, 1, _record(wins))
	assert_array(_names(cast.bosses)).is_equal(["The Vacuum Wraith"])
	assert_str(cast.problem()).is_empty()
	assert_array(front.cast(party, 1).bosses).is_empty()


## The ending told for a party that beat two bosses has a beat for each of them.
func test_the_epilogue_tells_a_beat_for_every_boss_the_party_beat() -> void:
	var campaign := CampaignState.new()
	campaign.rng_seed = 11
	var front := HllWorldFront.new()
	front.begin(campaign, HllVariety.new())
	front.start_day(campaign, null)
	front.note_night(&"won", [BABY] as Array[StringName], campaign)
	var payload := HllSaveSamples.payload()
	var wins: Array[StringName] = [WRAITH, SOCK]
	payload["bosses"] = _record(wins).to_dict()
	var accept := HllEndingTransition.from_callable(
		func(_p: String, sent: Dictionary, _e: StringName) -> Dictionary:
			return {"ok": true, "status": 0, "message": "", "payload": sent}
	)
	var party := [{"id": BABY, "name": "Ana"}]
	var done := front.finish_generation(PATH, payload, party, campaign, 1, accept)
	assert_bool(done.ok()).override_failure_message(done.message).is_true()
	var told := "\n".join(front.epilogue_lines)
	assert_bool(told.contains("Vacuum Wraith")).is_true()
	assert_bool(told.contains("Mismatched Sock Monster")).is_true()
	# A save without a battle record (or with a damaged one) tells the same ending without bosses.
	payload["bosses"] = {"version": 99}
	var again := HllWorldFront.new()
	again.begin(campaign, HllVariety.new())
	again.start_day(campaign, null)
	done = again.finish_generation(PATH, payload, party, campaign, 1, accept)
	assert_bool(done.ok()).is_true()
	assert_bool("\n".join(again.epilogue_lines).contains("Vacuum Wraith")).is_false()
