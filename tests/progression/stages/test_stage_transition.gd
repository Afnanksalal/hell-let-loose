extends GdUnitTestSuite
## A character moves to the next stage at dawn when play says they are ready. The step writes
## only the stage; a refusal leaves the character as they were.

var catalogue: HllStageCatalogue
var rules: HllAgeRules
var legacy: HllLegacy
var book: HllStageBook
var state: CampaignState


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	rules = HllAgeRules.load_default()
	legacy = HllStageSamples.legacy_at(&"ana", 0, 0)
	book = HllStageBook.new()
	state = CampaignState.new()


func _try(now: HllStageSignals, phase: Phase.Id = Phase.Id.DAWN) -> HllStageTransition:
	return HllStageTransition.try_advance(catalogue, rules, legacy, book, &"ana", state, now, phase)


func _prime_baby() -> HllStageSignals:
	var start := HllStageSignals.new()
	book.enter_stage(&"ana", 0, start)
	return start


func test_a_ready_baby_becomes_a_toddler_at_dawn() -> void:
	var baby := catalogue.at(0)
	var start := _prime_baby()
	state.day_index = baby.min_days
	var step := _try(HllStageSamples.full_gain(baby, start))
	assert_bool(step.advanced()).is_true()
	assert_int(step.from_stage).is_equal(0)
	assert_int(step.to_stage).is_equal(1)
	assert_int(legacy.stage_of(&"ana")).is_equal(1)
	assert_int(legacy.since_day_of(&"ana")).is_equal(baby.min_days)
	assert_int(state.get_q(&"stage_ana")).is_equal(1)
	assert_str(String(state.journal.back()["kind"])).is_equal("age")
	assert_int(state.journal.back()["data"]["to"]).is_equal(1)


func test_the_new_stage_starts_counting_from_where_the_old_one_ended() -> void:
	var baby := catalogue.at(0)
	var start := _prime_baby()
	state.day_index = baby.min_days
	var end := HllStageSamples.full_gain(baby, start)
	assert_bool(_try(end).advanced()).is_true()
	var fresh := book.baseline_for(&"ana", 1, end)
	assert_float(fresh.milestones).is_equal(end.milestones)
	state.day_index = baby.min_days + catalogue.at(1).min_days
	var step := _try(end)
	assert_int(step.pacing.check).is_equal(HllStagePacing.Check.NEEDS_PROGRESS)
	assert_float(step.pacing.progress).is_equal(0.0)
	assert_int(legacy.stage_of(&"ana")).is_equal(1)


func test_any_other_phase_changes_nothing() -> void:
	var baby := catalogue.at(0)
	var start := _prime_baby()
	state.day_index = baby.min_days
	for phase: Phase.Id in [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.RESULT]:
		var step := _try(HllStageSamples.full_gain(baby, start), phase)
		assert_int(step.status).is_equal(HllStageTransition.Status.WRONG_PHASE)
		assert_bool(step.pacing.ready()).is_true()
	assert_int(legacy.stage_of(&"ana")).is_equal(0)
	assert_array(state.journal).is_empty()


func test_not_ready_changes_nothing_and_says_why() -> void:
	var start := _prime_baby()
	state.day_index = 3
	var early := _try(HllStageSamples.full_gain(catalogue.at(0), start))
	assert_int(early.status).is_equal(HllStageTransition.Status.NOT_YET)
	assert_int(early.pacing.check).is_equal(HllStagePacing.Check.TOO_SOON)
	state.day_index = 100
	var idle := _try(start)
	assert_int(idle.pacing.check).is_equal(HllStagePacing.Check.NEEDS_PROGRESS)
	assert_int(legacy.stage_of(&"ana")).is_equal(0)
	assert_array(state.journal).is_empty()


func test_an_unknown_character_changes_nothing() -> void:
	var step := HllStageTransition.try_advance(
		catalogue, rules, legacy, book, &"zed", state, HllStageSignals.new(), Phase.Id.DAWN
	)
	assert_int(step.status).is_equal(HllStageTransition.Status.UNKNOWN_ACTOR)
	assert_dict(legacy.stages).has_size(1)
	assert_dict(book.baselines).is_empty()


func test_the_adult_stays_an_adult() -> void:
	legacy = HllStageSamples.legacy_at(&"ana", 4, 0)
	state.day_index = 100000
	var step := _try(HllStageSamples.signals(99.0, 99.0, 99.0, 99.0))
	assert_int(step.pacing.check).is_equal(HllStagePacing.Check.FINAL_STAGE)
	assert_int(legacy.stage_of(&"ana")).is_equal(4)


func test_mismatched_data_is_refused() -> void:
	var broken := HllStageCatalogue.new()
	broken.problems.append("broken")
	var step := HllStageTransition.try_advance(
		broken, rules, legacy, book, &"ana", state, HllStageSignals.new(), Phase.Id.DAWN
	)
	assert_int(step.status).is_equal(HllStageTransition.Status.DATA_MISMATCH)
	var two := (
		HllAgeRules
		. from_dict(
			{
				"version": 1,
				"trigger": {"boundary": "dawn", "min_days_between": 0},
				"stages":
				[
					{"id": "a", "min_age_days": 0, "milestones": 0, "committed": true},
					{"id": "b", "min_age_days": 1, "milestones": 0, "committed": true},
				],
				"party": {"max_peer_gap": 1, "mentor_power_scale": 0.5, "minor_assist_bonus": 0.1},
			}
		)
	)
	var other := HllStageTransition.try_advance(
		catalogue, two, legacy, book, &"ana", state, HllStageSignals.new(), Phase.Id.DAWN
	)
	assert_int(other.status).is_equal(HllStageTransition.Status.DATA_MISMATCH)


func test_the_step_touches_only_the_stage() -> void:
	var baby := catalogue.at(0)
	var start := _prime_baby()
	state.day_index = baby.min_days
	state.set_q(&"cosmetic_hat", true)
	state.set_q(&"mem_dog", 0.7)
	var memory := HllMemory.new()
	memory.learn(&"dog", state)
	var entries_before := memory.entries.duplicate(true)
	var qualities_before := state.qualities.duplicate(true)
	assert_bool(_try(HllStageSamples.full_gain(baby, start)).advanced()).is_true()
	qualities_before[&"stage_ana"] = 1
	assert_dict(state.qualities).is_equal(qualities_before)
	assert_dict(memory.entries).is_equal(entries_before)


func test_the_teen_needs_arcs_to_become_an_adult() -> void:
	var teen := catalogue.at(3)
	legacy = HllStageSamples.legacy_at(&"ana", 3, 0)
	var start := HllStageSignals.new()
	book.enter_stage(&"ana", 3, start)
	state.day_index = teen.min_days + 40
	var gain := HllStageSamples.full_gain(teen, start)
	var blocked := _try(gain)
	assert_int(blocked.pacing.check).is_equal(HllStagePacing.Check.NEEDS_ARCS)
	HllStageSamples.finish_arcs(teen, state, 2)
	assert_bool(_try(gain).advanced()).is_false()
	HllStageSamples.finish_arcs(teen, state, 3)
	var done := _try(gain)
	assert_bool(done.advanced()).is_true()
	assert_int(legacy.stage_of(&"ana")).is_equal(4)


func test_a_first_look_records_the_start_once() -> void:
	state.day_index = 2
	var now := HllStageSamples.signals(2.0, 2.0, 0.0, 0.0)
	_try(now)
	var kept := book.baseline_for(&"ana", 0, HllStageSamples.signals(9.0, 9.0, 9.0, 9.0))
	assert_float(kept.milestones).is_equal(2.0)


func test_a_full_life_has_different_lengths_for_different_play() -> void:
	var engaged := _live(1.0)
	var casual := _live(0.6)
	var lazy := _live(0.35)
	for i in 4:
		assert_int(engaged[i]).is_less_equal(casual[i])
		assert_int(casual[i]).is_less_equal(lazy[i])
	assert_int(engaged[3]).is_less(lazy[3])
	assert_int(engaged.size()).is_equal(4)
	assert_int(engaged[3]).is_greater(engaged[0])


## Lives one character through all stages, earning `rate` of each target per day of the stage's
## minimum length; returns the number of days each stage lasted.
func _live(rate: float) -> Array[int]:
	var local_legacy := HllStageSamples.legacy_at(&"ana", 0, 0)
	var local_book := HllStageBook.new()
	var local_state := CampaignState.new()
	var lengths: Array[int] = []
	var earned := HllStageSignals.new()
	var baseline := HllStageSignals.new()
	local_book.enter_stage(&"ana", 0, baseline)
	for day in range(1, 2000):
		local_state.day_index = day
		var stage := local_legacy.stage_of(&"ana")
		if stage >= catalogue.final_index():
			break
		var profile := catalogue.at(stage)
		var in_stage := day - local_legacy.since_day_of(&"ana")
		var share := minf(rate * float(in_stage) / float(maxi(profile.min_days, 1)), 1.0)
		earned = HllStageSamples.signals(
			baseline.milestones + float(profile.targets[&"milestones"]) * share,
			baseline.memories + float(profile.targets[&"memories"]) * share,
			baseline.story + float(profile.targets[&"story"]) * share,
			baseline.mastery + float(profile.targets[&"mastery"]) * share
		)
		if profile.arcs_required > 0 and in_stage > profile.min_days / 2:
			HllStageSamples.finish_arcs(profile, local_state, profile.arcs_required)
		var step := HllStageTransition.try_advance(
			catalogue, rules, local_legacy, local_book, &"ana", local_state, earned, Phase.Id.DAWN
		)
		if step.advanced():
			lengths.append(in_stage)
			baseline = earned
	return lengths
