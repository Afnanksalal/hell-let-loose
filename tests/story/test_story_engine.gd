# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The story engine: offers, fallbacks for missing participants, interruption, refusals that
## change nothing, contradiction guard, journal effects and party votes.

const ANA := &"ana"
const BEN := &"ben"
const CARA := &"cara"

var _state: CampaignState
var _engine: HllStoryEngine


func before_test() -> void:
	_start(HllContent.load_all(), 1)


func _start(registry: HllRegistry, day: int, flags: Dictionary = {}) -> void:
	_state = CampaignState.new()
	_state.rng_seed = 11
	_state.day_index = day
	for key: StringName in flags:
		_state.set_q(key, flags[key])
	_engine = HllStoryEngine.new(registry, _state)


func _snapshot() -> Dictionary:
	return {"state": _state.to_dict(), "journal": _engine.journal.to_dict()}


func _take(index: int, who: Array[StringName] = [ANA]) -> HllStoryEngine.Outcome:
	return _engine.choose(index, who)


func _id_of(offer: HllStoryEngine.Offer) -> String:
	return String(offer.storylet.id) if offer.storylet != null else ""


# --- offering ---------------------------------------------


func test_the_day_offers_the_episode_start_and_waits_for_a_choice() -> void:
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_int(offer.status).is_equal(HllStoryEngine.OfferStatus.OFFERED)
	assert_str(_id_of(offer)).is_equal("ep1_day_sock_trail")
	assert_array(offer.choices).contains_exactly([0, 1, 2])
	assert_bool(_engine.has_pending()).is_true()
	assert_bool(_engine.selector.has_fired(_state, &"ep1_day_sock_trail")).is_true()


func test_the_first_day_is_left_free_for_house_play() -> void:
	_start(HllContent.load_all(), 0)
	assert_str(_id_of(_engine.begin_phase(Phase.Id.DAY))).is_not_equal("ep1_day_sock_trail")


func test_a_phase_with_nothing_eligible_says_so() -> void:
	_start(HllStoryFixtures.registry([HllStoryFixtures.storylet(&"night_only", Phase.Id.NIGHT)]), 0)
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_int(offer.status).is_equal(HllStoryEngine.OfferStatus.NOTHING)
	assert_object(offer.storylet).is_null()
	assert_bool(_engine.has_pending()).is_false()


func test_a_waiting_storylet_is_offered_again_instead_of_a_new_roll() -> void:
	var first := _engine.begin_phase(Phase.Id.DAY)
	_state.set_q(&"vase_broken", true)
	var again := _engine.begin_phase(Phase.Id.DAY)
	assert_int(again.status).is_equal(HllStoryEngine.OfferStatus.RESUMED)
	assert_str(_id_of(again)).is_equal(_id_of(first))


func test_a_pending_storylet_of_another_phase_is_dropped_on_the_next_phase() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	var sunset := _engine.begin_phase(Phase.Id.SUNSET)
	assert_int(sunset.status).is_not_equal(HllStoryEngine.OfferStatus.RESUMED)
	assert_str(String(_engine.journal.pending.get("storylet", ""))).is_not_equal(
		"ep1_day_sock_trail"
	)


func test_the_same_seed_and_state_give_the_same_story() -> void:
	var runs: Array = []
	for _round in 2:
		_start(HllContent.load_all(), 2)
		var seen: Array[String] = []
		for phase: Phase.Id in Phase.ORDER:
			var offer := _engine.begin_phase(phase)
			seen.append(_id_of(offer))
			if offer.has_story():
				_take(offer.choices[0])
		runs.append(seen)
	assert_array(runs[0]).is_equal(runs[1])


# --- a choice and its effects -----------------------------


func test_a_choice_applies_effects_journal_entries_and_the_clue_flag() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	var outcome := _take(0)
	assert_int(outcome.status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_object(outcome.follow_up).is_null()
	assert_bool(_state.has_flag(&"ep1_started")).is_true()
	assert_bool(_state.has_flag(&"ep1_trail")).is_true()
	assert_float(float(_state.get_q(&"suspicion"))).is_equal(4.0)
	assert_str(_engine.journal.objective_state(&"ep1_find_source")).is_equal("active")
	assert_bool(_engine.journal.has_shared_clue(&"ep1_clue_crumbs")).is_true()
	assert_bool(_state.has_flag(&"clue_ep1_clue_crumbs")).is_true()
	assert_bool(_engine.has_pending()).is_false()
	var last: Dictionary = _state.journal[_state.journal.size() - 1]
	assert_str(String(last["kind"])).is_equal("choice")


func test_a_story_flag_from_the_day_changes_what_sunset_can_offer() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_take(0)
	assert_str(_id_of(_engine.begin_phase(Phase.Id.SUNSET))).is_equal("ep1_sunset_laundry_chat")
	_start(HllContent.load_all(), 1)
	assert_str(_id_of(_engine.begin_phase(Phase.Id.SUNSET))).is_not_equal("ep1_sunset_laundry_chat")


func test_the_clue_found_by_ignoring_the_trail_is_offered_back_at_sunset() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_take(2)
	assert_bool(_state.has_flag(&"clue_ep1_clue_crumbs")).is_false()
	var offer := _engine.begin_phase(Phase.Id.SUNSET)
	assert_array(offer.choices).contains_exactly([0, 1, 2, 3])
	_take(3)
	assert_bool(_engine.journal.has_shared_clue(&"ep1_clue_crumbs")).is_true()


func test_the_catch_up_choice_is_hidden_from_a_party_that_already_has_the_clue() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_take(0)
	var offer := _engine.begin_phase(Phase.Id.SUNSET)
	assert_array(offer.choices).contains_exactly([0, 1, 2])


func test_a_follow_up_is_fired_and_becomes_the_waiting_storylet() -> void:
	_start(HllContent.load_all(), 1, {&"ep1_started": true, &"clue_ep1_clue_laundry": true})
	var offer := _engine.begin_phase(Phase.Id.NIGHT)
	assert_str(_id_of(offer)).is_equal("ep1_night_sock_monster")
	assert_array(offer.choices).contains_exactly([0, 2])
	var outcome := _take(2)
	assert_int(outcome.status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_str(String(outcome.follow_up.id)).is_equal("ep1_night_basket")
	assert_bool(_engine.has_pending()).is_true()
	assert_bool(_engine.selector.has_fired(_state, &"ep1_night_basket")).is_true()
	_take(0)
	assert_bool(_state.has_flag(&"night_opened")).is_true()
	assert_bool(_engine.journal.has_shared_clue(&"ep1_clue_basket")).is_true()


func test_a_shared_clue_is_credited_to_the_first_character_and_a_personal_one_to_each_supporter(
) -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_take(1, [ANA, BEN])
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", ANA)).is_true()
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", BEN)).is_true()
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", CARA)).is_false()


# --- refusals change nothing ------------------------------


func test_a_choice_with_nothing_waiting_is_refused() -> void:
	var before := _snapshot()
	assert_int(_take(0).status).is_equal(HllStoryEngine.ChoiceStatus.NO_STORYLET)
	assert_dict(_snapshot()).is_equal(before)


func test_an_index_out_of_range_is_refused_and_the_next_valid_choice_still_works() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	var before := _snapshot()
	for bad in [-1, 3, 99, -2147483648, 2147483647]:
		assert_int(_take(bad).status).is_equal(HllStoryEngine.ChoiceStatus.NOT_AVAILABLE)
	assert_dict(_snapshot()).is_equal(before)
	assert_int(_take(1).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)


func test_a_hidden_choice_is_refused() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	_take(0)
	_engine.begin_phase(Phase.Id.SUNSET)
	var before := _snapshot()
	assert_int(_take(3).status).is_equal(HllStoryEngine.ChoiceStatus.NOT_AVAILABLE)
	assert_dict(_snapshot()).is_equal(before)


func test_a_late_request_for_an_old_offer_is_stale() -> void:
	var offer := _engine.begin_phase(Phase.Id.DAY)
	var before := _snapshot()
	assert_int(_engine.choose(0, [ANA], offer.serial + 1).status).is_equal(
		HllStoryEngine.ChoiceStatus.STALE
	)
	assert_dict(_snapshot()).is_equal(before)
	assert_int(_engine.choose(0, [ANA], offer.serial).status).is_equal(
		HllStoryEngine.ChoiceStatus.APPLIED
	)


func test_a_choice_twice_applies_once() -> void:
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_int(_engine.choose(0, [ANA], offer.serial).status).is_equal(
		HllStoryEngine.ChoiceStatus.APPLIED
	)
	var after_first := _snapshot()
	assert_int(_engine.choose(0, [ANA], offer.serial).status).is_equal(
		HllStoryEngine.ChoiceStatus.NO_STORYLET
	)
	assert_dict(_snapshot()).is_equal(after_first)


# --- participants -----------------------------------------


func test_an_away_participant_plays_the_fallback_and_the_original_can_return() -> void:
	_state.set_q(&"away_dog", true)
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_int(offer.status).is_equal(HllStoryEngine.OfferStatus.FALLBACK)
	assert_str(_id_of(offer)).is_equal("ep1_day_sock_trail_alone")
	assert_str(String(offer.replaced)).is_equal("ep1_day_sock_trail")
	assert_array(offer.away).contains_exactly([&"dog"])
	assert_array(offer.choices).contains_exactly([0, 1])
	assert_bool(_engine.selector.has_fired(_state, &"ep1_day_sock_trail")).is_false()


func test_a_participant_with_no_stand_in_leaves_the_phase_explicitly_unavailable() -> void:
	var lonely := HllStoryFixtures.storylet(&"lonely", Phase.Id.DAY)
	lonely.participants = [&"dog"]
	_start(HllStoryFixtures.registry([lonely]), 0, {&"away_dog": true})
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_int(offer.status).is_equal(HllStoryEngine.OfferStatus.UNAVAILABLE)
	assert_str(String(offer.replaced)).is_equal("lonely")
	assert_array(offer.away).contains_exactly([&"dog"])
	assert_bool(_engine.has_pending()).is_false()
	assert_bool(_engine.selector.has_fired(_state, &"lonely")).is_false()
	# When the dog is back the same storylet plays.
	_state.set_q(&"away_dog", false)
	assert_int(_engine.begin_phase(Phase.Id.DAY).status).is_equal(
		HllStoryEngine.OfferStatus.OFFERED
	)


func test_a_participant_leaving_while_a_story_waits_swaps_in_the_fallback() -> void:
	var offer := _engine.begin_phase(Phase.Id.DAY)
	assert_str(_id_of(offer)).is_equal("ep1_day_sock_trail")
	var swapped := _engine.set_away(&"dog", true)
	assert_int(swapped.status).is_equal(HllStoryEngine.OfferStatus.FALLBACK)
	assert_str(_id_of(swapped)).is_equal("ep1_day_sock_trail_alone")
	assert_str(String(_engine.journal.pending["storylet"])).is_equal("ep1_day_sock_trail_alone")
	assert_int(_engine.choose(0, [ANA], offer.serial).status).is_equal(
		HllStoryEngine.ChoiceStatus.STALE
	)
	assert_int(_engine.choose(0, [ANA], swapped.serial).status).is_equal(
		HllStoryEngine.ChoiceStatus.APPLIED
	)


func test_a_participant_leaving_with_no_stand_in_drops_the_waiting_story() -> void:
	var lonely := HllStoryFixtures.storylet(&"lonely", Phase.Id.DAY)
	lonely.participants = [&"dog"]
	_start(HllStoryFixtures.registry([lonely]), 0)
	_engine.begin_phase(Phase.Id.DAY)
	var dropped := _engine.set_away(&"dog", true)
	assert_int(dropped.status).is_equal(HllStoryEngine.OfferStatus.UNAVAILABLE)
	assert_bool(_engine.has_pending()).is_false()


func test_unrelated_or_returning_participants_change_no_offer() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	assert_object(_engine.set_away(&"mom", true)).is_null()
	assert_object(_engine.set_away(&"dog", false)).is_null()
	assert_str(String(_engine.journal.pending["storylet"])).is_equal("ep1_day_sock_trail")


# --- interruption -----------------------------------------


func _to_sunset_with_open_objective() -> HllStoryEngine.Offer:
	_engine.begin_phase(Phase.Id.DAY)
	_take(0)
	return _engine.begin_phase(Phase.Id.SUNSET)


func test_an_interruption_freezes_objectives_and_blocks_offers_and_choices() -> void:
	var offer := _to_sunset_with_open_objective()
	assert_int(_engine.interrupt("the host's connection dropped")).is_equal(1)
	assert_bool(_engine.interrupted).is_true()
	assert_str(_engine.journal.objective_state(&"ep1_find_source")).is_equal("interrupted")
	var before := _snapshot()
	assert_int(_engine.begin_phase(Phase.Id.NIGHT).status).is_equal(
		HllStoryEngine.OfferStatus.INTERRUPTED
	)
	assert_int(_take(0).status).is_equal(HllStoryEngine.ChoiceStatus.INTERRUPTED)
	assert_dict(_snapshot()).is_equal(before)
	assert_str(_engine.journal.pending["storylet"]).is_equal(String(offer.storylet.id))


func test_resuming_reoffers_the_same_storylet_and_restores_the_objective() -> void:
	var offer := _to_sunset_with_open_objective()
	_engine.interrupt("paused")
	var again := _engine.resume()
	assert_int(again.status).is_equal(HllStoryEngine.OfferStatus.RESUMED)
	assert_str(_id_of(again)).is_equal(_id_of(offer))
	assert_str(_engine.journal.objective_state(&"ep1_find_source")).is_equal("active")
	assert_int(_take(0).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)


func test_resuming_with_nothing_waiting_offers_nothing() -> void:
	_engine.interrupt("paused")
	assert_int(_engine.resume().status).is_equal(HllStoryEngine.OfferStatus.NOTHING)
	assert_bool(_engine.interrupted).is_false()


func test_an_interruption_through_a_save_resumes_on_the_same_storylet() -> void:
	var offer := _to_sunset_with_open_objective()
	_engine.interrupt("quit to title")
	var saved_state := _state.to_dict()
	var saved_journal := _engine.journal.to_dict()
	var restored_state := CampaignState.from_dict(saved_state)
	var restored := HllStoryEngine.new(
		HllContent.load_all(), restored_state, HllStoryJournal.from_dict(saved_journal)
	)
	var again := restored.resume()
	assert_str(_id_of(again)).is_equal(_id_of(offer))
	assert_str(restored.journal.objective_state(&"ep1_find_source")).is_equal("active")
	assert_int(restored.choose(0, [ANA]).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)


# --- contradictions and bad content -----------------------


func _custom(choices: Array) -> void:
	var s := HllStoryFixtures.storylet(&"custom", Phase.Id.DAY, choices)
	_start(HllStoryFixtures.registry([s], [HllStoryFixtures.clue(&"c", &"")]), 0)
	_engine.begin_phase(Phase.Id.DAY)


func test_a_choice_that_would_set_rival_flags_together_is_refused_and_changes_nothing() -> void:
	_custom(
		[
			HllStoryFixtures.choice(
				"bad",
				[HllStoryFixtures.set_flag(&"night_won"), HllStoryFixtures.set_flag(&"night_lost")]
			),
			HllStoryFixtures.choice("fine", [HllStoryFixtures.set_flag(&"dog_friend")]),
		]
	)
	var before := _snapshot()
	var outcome := _take(0)
	assert_int(outcome.status).is_equal(HllStoryEngine.ChoiceStatus.CONTRADICTION)
	assert_array(outcome.problems).contains_exactly(
		["flags night_won, night_lost are true together"]
	)
	assert_dict(_snapshot()).is_equal(before)
	assert_int(_take(1).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_bool(_state.has_flag(&"dog_friend")).is_true()


func test_a_counter_pushed_out_of_range_is_not_a_contradiction_because_it_is_clamped() -> void:
	_custom([HllStoryFixtures.choice("x", [HllStoryFixtures.add(&"suspicion", 500.0)])])
	assert_int(_take(0).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_float(float(_state.get_q(&"suspicion"))).is_equal(100.0)


func test_an_old_contradiction_does_not_block_every_later_choice() -> void:
	_custom([HllStoryFixtures.choice("x", [HllStoryFixtures.set_flag(&"dog_friend")])])
	_state.set_q(&"night_won", true)
	_state.set_q(&"night_lost", true)
	assert_int(_take(0).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_array(_engine.state_problems()).has_size(1)


func test_a_choice_naming_an_unknown_clue_is_refused() -> void:
	_custom(
		[
			HllStoryFixtures.choice(
				"x",
				[HllStoryFixtures.set_flag(&"dog_friend")],
				[],
				&"",
				[HllStoryFixtures.journal("discover", &"ghost")]
			)
		]
	)
	var before := _snapshot()
	var outcome := _take(0)
	assert_int(outcome.status).is_equal(HllStoryEngine.ChoiceStatus.INVALID_CONTENT)
	assert_array(outcome.problems).contains_exactly(["unknown clue 'ghost'"])
	assert_dict(_snapshot()).is_equal(before)


func test_completing_without_enough_clues_ends_the_objective_as_failed() -> void:
	_start(HllContent.load_all(), 1, {&"ep1_started": true, &"night_won": true})
	_engine.journal.open_objective(&"ep1_find_source", 1)
	_engine.journal.discover(&"ep1_clue_crumbs", HllClue.Scope.SHARED, ANA, 1)
	_engine.begin_phase(Phase.Id.DAWN)
	_take(0)
	assert_str(_engine.journal.objective_state(&"ep1_find_source")).is_equal("failed")
	assert_bool(_state.has_flag(&"ep1_done")).is_true()


func test_completing_with_enough_clues_completes_the_objective() -> void:
	_start(HllContent.load_all(), 1, {&"ep1_started": true, &"night_won": true})
	_engine.journal.open_objective(&"ep1_find_source", 1)
	_engine.journal.discover(&"ep1_clue_crumbs", HllClue.Scope.SHARED, ANA, 1)
	_engine.journal.discover(&"ep1_clue_laundry", HllClue.Scope.SHARED, ANA, 1)
	_engine.begin_phase(Phase.Id.DAWN)
	_take(0)
	assert_str(_engine.journal.objective_state(&"ep1_find_source")).is_equal("done")


# --- votes ------------------------------------------------


func test_the_most_votes_win_and_the_supporters_are_listed() -> void:
	var result := HllStoryVote.tally({&"ana": 1, &"ben": 1, &"cara": 0}, [0, 1, 2], 5)
	assert_int(result.status).is_equal(HllStoryVote.Status.VOTED)
	assert_int(result.index).is_equal(1)
	assert_array(result.supporters).contains_exactly([&"ana", &"ben"])


func test_a_tie_is_broken_by_the_seed_and_never_by_order() -> void:
	var picks: Dictionary = {}
	for seed_value in 40:
		var forward := HllStoryVote.tally({&"ana": 0, &"ben": 2}, [0, 1, 2], seed_value)
		var backward := HllStoryVote.tally({&"ben": 2, &"ana": 0}, [0, 1, 2], seed_value)
		assert_int(forward.status).is_equal(HllStoryVote.Status.TIE_BROKEN)
		assert_int(forward.index).is_equal(backward.index)
		picks[forward.index] = true
	assert_array(picks.keys()).contains_exactly_in_any_order([0, 2])


func test_votes_for_choices_not_on_offer_or_of_the_wrong_type_are_ignored() -> void:
	var result := HllStoryVote.tally(
		{&"ana": 5, &"ben": "1", &"cara": 1.5, &"dan": 2, 7: 2}, [0, 2], 1
	)
	assert_int(result.index).is_equal(2)
	assert_int(result.ignored).is_equal(4)
	assert_array(result.supporters).contains_exactly([&"dan"])


func test_no_valid_vote_takes_the_first_offered_choice() -> void:
	var result := HllStoryVote.tally({}, [1, 2], 1)
	assert_int(result.status).is_equal(HllStoryVote.Status.NO_VOTES)
	assert_int(result.index).is_equal(1)
	assert_int(HllStoryVote.tally({&"ana": 9}, [1, 2], 1).index).is_equal(1)


func test_nothing_offered_gives_no_index() -> void:
	assert_int(HllStoryVote.tally({&"ana": 0}, [], 1).index).is_equal(-1)


func test_the_party_vote_settles_the_waiting_story() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	var outcome := _engine.choose_by_vote({ANA: 1, BEN: 1, CARA: 0})
	assert_int(outcome.status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_bool(_state.has_flag(&"ep1_started")).is_true()
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", ANA)).is_true()
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", BEN)).is_true()
	assert_bool(_engine.journal.has_clue(&"ep1_clue_dog_nose", CARA)).is_false()
	assert_bool(_state.has_flag(&"ep1_trail")).is_false()


func test_a_party_that_does_not_vote_still_moves_the_story_on() -> void:
	_engine.begin_phase(Phase.Id.DAY)
	assert_int(_engine.choose_by_vote({}).status).is_equal(HllStoryEngine.ChoiceStatus.APPLIED)
	assert_bool(_state.has_flag(&"ep1_trail")).is_true()


func test_a_party_vote_with_nothing_waiting_is_refused() -> void:
	assert_int(_engine.choose_by_vote({ANA: 0}).status).is_equal(
		HllStoryEngine.ChoiceStatus.NO_STORYLET
	)
