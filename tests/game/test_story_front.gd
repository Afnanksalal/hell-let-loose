extends GdUnitTestSuite
## The game's story front: offers as plain data, the party's votes, settling a choice,
## players leaving, and the vote request the host accepts.

var _campaign: CampaignState
var _front: HllStoryFront


func before_test() -> void:
	_campaign = CampaignState.new()
	_campaign.rng_seed = 21
	_front = HllStoryFront.new()
	_front.begin(_campaign)
	_front.set_voters([&"peer_1", &"peer_2"])


func _day_offer() -> Dictionary:
	var offer := _front.offer(Phase.Id.DAY)
	assert_str(String(offer["id"])).is_not_empty()
	return offer


func test_an_offer_is_plain_data_with_a_serial_and_the_choices_on_offer() -> void:
	var offer := _day_offer()
	assert_dict(HllSaveCodec.plain_data(offer)).is_equal(offer)
	assert_int(int(offer["serial"])).is_greater(0)
	assert_array(offer["choices"]).is_not_empty()
	assert_int((offer["cues"] as Array).size()).is_less_equal(HllStoryFront.CUE_LIMIT)


func test_the_choice_settles_only_when_everyone_voted() -> void:
	var offer := _day_offer()
	var pick: int = offer["choices"][0]
	assert_str(_front.vote(&"peer_1", pick, offer["serial"])).is_empty()
	assert_bool(_front.ready()).is_false()
	assert_str(_front.vote(&"peer_2", pick, offer["serial"])).is_empty()
	assert_bool(_front.ready()).is_true()
	var outcome := _front.settle()
	assert_int(outcome["serial"]).is_equal(offer["serial"])
	assert_int(outcome["index"]).is_equal(pick)
	assert_int(outcome["status"]).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_dict(HllSaveCodec.plain_data(outcome)).is_equal(outcome)


func test_bad_votes_are_refused_with_a_reason() -> void:
	var offer := _day_offer()
	var pick: int = offer["choices"][0]
	assert_str(_front.vote(&"peer_1", pick, int(offer["serial"]) + 7)).contains("out of date")
	assert_str(_front.vote(&"peer_1", 99, offer["serial"])).contains("not available")
	assert_str(_front.vote(&"stranger", pick, offer["serial"])).contains("not voting")
	_front.vote(&"peer_2", pick, offer["serial"])
	assert_bool(_front.ready()).is_false()


func test_nothing_to_vote_on_is_said_plainly() -> void:
	assert_str(_front.vote(&"peer_1", 0, 1)).contains("nothing")
	assert_bool(_front.ready()).is_false()
	assert_int(_front.settle()["index"]).is_equal(-1)


func test_the_wait_ends_and_the_votes_so_far_decide() -> void:
	var offer := _day_offer()
	var pick: int = offer["choices"][offer["choices"].size() - 1]
	_front.vote(&"peer_1", pick, offer["serial"])
	assert_bool(_front.wait(HllStoryFront.VOTE_SECONDS * 0.5)).is_false()
	assert_bool(_front.wait(HllStoryFront.VOTE_SECONDS)).is_true()
	assert_int(_front.settle()["index"]).is_equal(pick)


func test_a_player_who_left_no_longer_holds_up_the_choice() -> void:
	var offer := _day_offer()
	_front.vote(&"peer_1", offer["choices"][0], offer["serial"])
	_front.set_away(&"peer_2", true)
	_front.set_voters([&"peer_1"])
	assert_bool(_front.ready()).is_true()


func test_coming_back_keeps_the_vote_already_cast() -> void:
	var offer := _day_offer()
	_front.vote(&"peer_1", offer["choices"][0], offer["serial"])
	_front.set_away(&"peer_1", false)
	_front.vote(&"peer_2", offer["choices"][0], offer["serial"])
	assert_bool(_front.ready()).is_true()


func test_the_same_seed_and_votes_tell_the_same_story() -> void:
	var a := _play_two_phases(31)
	var b := _play_two_phases(31)
	assert_array(a).is_equal(b)


func _play_two_phases(seed_value: int) -> Array:
	var state := CampaignState.new()
	state.rng_seed = seed_value
	var front := HllStoryFront.new()
	front.begin(state)
	front.set_voters([&"ana"])
	var seen: Array = []
	for phase: Phase.Id in [Phase.Id.DAY, Phase.Id.SUNSET]:
		var offer := front.offer(phase)
		seen.append(offer["id"])
		while front.current != null:
			front.vote(&"ana", front.current.choices[0], front.current.serial)
			var outcome := front.settle()
			seen.append(outcome["index"])
	return seen


func test_the_journal_is_the_engines_and_goes_into_the_save() -> void:
	_day_offer()
	assert_object(_front.journal()).is_same(_front.engine.journal)


func test_the_vote_request_spec_fixes_shape_and_phases() -> void:
	var spec := HllGame._story_choice_spec()
	assert_str(spec.check_payload({"index": 0, "serial": 3})).is_empty()
	for bad: Dictionary in [
		{"index": 0}, {"index": -1, "serial": 1}, {"index": 0, "serial": 1, "x": 2}
	]:
		assert_str(spec.check_payload(bad)).is_not_empty()
	assert_bool(spec.require_running).is_true()
	assert_bool(spec.phases.has(Phase.Id.RESULT)).is_false()
