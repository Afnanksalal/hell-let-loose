extends GdUnitTestSuite
## Pure loop rules: party, memory fade, habits, morning summary.


func _fresh() -> Array:
	var campaign := CampaignState.new()
	var memory := HllMemory.new()
	var habits := HllMemory.new(HllLoopRules.habit_config())
	HllLoopRules.learn_party(memory, campaign, HllLoopRules.party_solo())
	return [campaign, memory, habits]


func test_coop_party_follows_peers_and_owners() -> void:
	var peers := {
		1: {"name": "Host", "color": 0, "ready": true},
		7: {"name": "Pal", "color": 2, "ready": true},
	}
	var squad := HllLoopRules.party_coop(peers)
	assert_int(squad["party"].size()).is_equal(2)
	assert_int(squad["owners"][&"peer_7"]).is_equal(7)
	assert_str(squad["party"][1]["name"]).is_equal("Pal")


func test_unused_moves_fade_over_three_days() -> void:
	var parts := _fresh()
	var campaign: CampaignState = parts[0]
	var memory: HllMemory = parts[1]
	var habits: HllMemory = parts[2]
	var start := memory.strength_of(&"binky_blast")
	for day in 3:
		HllLoopRules.end_day(campaign, memory, habits)
	assert_float(memory.strength_of(&"binky_blast")).is_less(start)
	assert_float(campaign.get_q(&"mem_binky_blast")).is_equal(memory.strength_of(&"binky_blast"))
	assert_float(campaign.get_q(HllMemory.AGE_QUALITY)).is_equal(3.0)


func test_used_move_stays_stronger_than_unused() -> void:
	var parts := _fresh()
	var campaign: CampaignState = parts[0]
	var memory: HllMemory = parts[1]
	memory.use(&"binky_blast", campaign)
	HllLoopRules.end_day(campaign, memory, parts[2])
	assert_float(memory.strength_of(&"binky_blast")).is_greater(memory.strength_of(&"diaper_bomb"))


func test_unfed_dog_forgets_you_after_days() -> void:
	var parts := _fresh()
	var campaign: CampaignState = parts[0]
	var habits: HllMemory = parts[2]
	campaign.set_q(&"dog_friend", true)
	HllLoopRules.practise(habits, campaign, HllLoopRules.HABIT_DOG)
	var days := 0
	while campaign.has_flag(&"dog_friend") and days < 20:
		HllLoopRules.end_day(campaign, parts[1], habits)
		days += 1
	assert_bool(campaign.has_flag(&"dog_friend")).is_false()
	assert_int(days).is_between(2, 8)


func test_fed_dog_stays_a_friend() -> void:
	var parts := _fresh()
	var campaign: CampaignState = parts[0]
	var habits: HllMemory = parts[2]
	campaign.set_q(&"dog_friend", true)
	for day in 8:
		HllLoopRules.practise(habits, campaign, HllLoopRules.HABIT_DOG)
		HllLoopRules.end_day(campaign, parts[1], habits)
	assert_bool(campaign.has_flag(&"dog_friend")).is_true()


func test_summary_reports_changes_and_memory() -> void:
	var parts := _fresh()
	var campaign: CampaignState = parts[0]
	var memory: HllMemory = parts[1]
	var habits: HllMemory = parts[2]
	var day_start := HllLoopRules.snapshot(campaign, memory, habits)
	campaign.set_q(&"suspicion", 25.0)
	campaign.set_q(&"vase_broken", true)
	memory.use(&"binky_blast", campaign)
	var notes := HllLoopRules.end_day(campaign, memory, habits)
	var summary := HllLoopRules.build_summary(day_start, campaign, memory, habits, "won", notes)
	assert_str(summary["night"]).is_equal("won")
	assert_float(summary["rows"][0]["to"]).is_equal(25.0)
	assert_array(summary["facts"]).contains(["The vase is in pieces."])
	var states: Array = summary["memory"].map(func(r: Dictionary) -> String: return r["state"])
	assert_array(states).contains(["gained", "fading"])
