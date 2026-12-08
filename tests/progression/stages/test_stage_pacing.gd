extends GdUnitTestSuite
## How long a stage lasts comes from play: signals gained inside the stage, a per-stage need
## curve, a minimum, and arcs for the teen. Time alone never moves anyone on.

var catalogue: HllStageCatalogue
var baby: HllStageProfile
var teen: HllStageProfile


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	baby = catalogue.by_id(&"baby")
	teen = catalogue.by_id(&"teen")


func _gain(profile: HllStageProfile, share: float) -> HllStageSignals:
	return HllStageSamples.signals(
		float(profile.targets[&"milestones"]) * share,
		float(profile.targets[&"memories"]) * share,
		float(profile.targets[&"story"]) * share,
		float(profile.targets[&"mastery"]) * share
	)


func test_the_need_starts_full_and_eases_to_the_floor() -> void:
	assert_float(HllStagePacing.need_at(baby, 0)).is_equal(1.0)
	assert_float(HllStagePacing.need_at(baby, baby.min_days)).is_equal(1.0)
	var mid := HllStagePacing.need_at(baby, 18)
	assert_float(mid).is_between(0.55, 1.0)
	assert_float(HllStagePacing.need_at(baby, baby.soft_max_days)).is_equal_approx(0.55, 0.0001)
	assert_float(HllStagePacing.need_at(baby, 10000)).is_equal_approx(baby.floor_need, 0.0001)


func test_the_need_never_rises_with_time() -> void:
	for i in catalogue.final_index():
		var stage := catalogue.at(i)
		var last := 2.0
		for day in range(0, stage.soft_max_days + 40):
			var need := HllStagePacing.need_at(stage, day)
			assert_float(need).is_less_equal(last)
			assert_float(need).is_greater_equal(stage.floor_need - 0.0001)
			last = need


func test_a_fully_engaged_baby_is_ready_on_the_first_allowed_day() -> void:
	var result := HllStagePacing.evaluate(baby, false, _gain(baby, 1.0), 0, baby.min_days)
	assert_bool(result.ready()).is_true()
	assert_float(result.progress).is_equal_approx(1.0, 0.0001)


func test_nobody_is_ready_before_the_minimum_whatever_they_did() -> void:
	var result := HllStagePacing.evaluate(baby, false, _gain(baby, 5.0), 0, baby.min_days - 1)
	assert_int(result.check).is_equal(HllStagePacing.Check.TOO_SOON)


func test_a_less_engaged_baby_takes_longer() -> void:
	var gain := _gain(baby, 0.7)
	var first_ready := -1
	for day in range(baby.min_days, baby.soft_max_days + 1):
		if HllStagePacing.evaluate(baby, false, gain, 0, day).ready():
			first_ready = day
			break
	assert_int(first_ready).is_greater(baby.min_days)
	assert_int(first_ready).is_less_equal(baby.soft_max_days)


func test_more_engagement_never_makes_a_stage_longer() -> void:
	var rng := HllTestRng.new(150)
	for run in 60:
		var low := rng.float_in(0.0, 1.0)
		var high := minf(low + rng.float_in(0.0, 1.0), 1.0)
		var stage := catalogue.at(rng.int_in(0, 3))
		var days := rng.int_in(0, stage.soft_max_days + 20)
		var arcs := rng.int_in(0, stage.arcs_required + 1)
		var a := HllStagePacing.evaluate(stage, false, _gain(stage, low), arcs, days)
		var b := HllStagePacing.evaluate(stage, false, _gain(stage, high), arcs, days)
		assert_float(b.progress).is_greater_equal(a.progress - 0.000001)
		if a.ready():
			assert_bool(b.ready()).is_true()


func test_time_alone_never_advances_anyone() -> void:
	for i in catalogue.final_index():
		var stage := catalogue.at(i)
		var result := HllStagePacing.evaluate(
			stage, false, HllStageSignals.new(), stage.arcs_required, stage.soft_max_days + 5000
		)
		assert_int(result.check).is_equal(HllStagePacing.Check.NEEDS_PROGRESS)
		assert_float(result.progress).is_less(result.need)


func test_the_final_stage_never_moves_on() -> void:
	var adult := catalogue.by_id(&"adult")
	var result := HllStagePacing.evaluate(adult, true, _gain(baby, 5.0), 9, 100000)
	assert_int(result.check).is_equal(HllStagePacing.Check.FINAL_STAGE)
	assert_bool(result.ready()).is_false()


func test_a_negative_day_count_is_treated_as_zero() -> void:
	var result := HllStagePacing.evaluate(baby, false, _gain(baby, 1.0), 0, -50)
	assert_int(result.days).is_equal(0)
	assert_int(result.check).is_equal(HllStagePacing.Check.TOO_SOON)


func test_the_teen_needs_its_arcs_even_with_full_progress() -> void:
	var gain := _gain(teen, 1.0)
	var no_arcs := HllStagePacing.evaluate(teen, false, gain, 0, teen.min_days + 200)
	assert_int(no_arcs.check).is_equal(HllStagePacing.Check.NEEDS_ARCS)
	var two := HllStagePacing.evaluate(teen, false, gain, 2, teen.min_days + 200)
	assert_int(two.check).is_equal(HllStagePacing.Check.NEEDS_ARCS)
	var three := HllStagePacing.evaluate(teen, false, gain, 3, teen.min_days + 200)
	assert_bool(three.ready()).is_true()


func test_the_teen_curve_stays_close_to_full_for_a_long_time() -> void:
	assert_float(HllStagePacing.need_at(teen, teen.min_days)).is_equal(1.0)
	assert_float(HllStagePacing.need_at(teen, teen.soft_max_days)).is_greater_equal(0.9)
	var baby_need := HllStagePacing.need_at(baby, baby.soft_max_days)
	assert_float(HllStagePacing.need_at(teen, teen.soft_max_days)).is_greater(baby_need)


func test_progress_counts_arcs_with_their_weight() -> void:
	var none := HllStagePacing.progress_of(teen, _gain(teen, 1.0), 0)
	var all := HllStagePacing.progress_of(teen, _gain(teen, 1.0), 3)
	assert_float(none).is_less(all)
	assert_float(all).is_equal_approx(1.0, 0.0001)
	var arcs_only := HllStagePacing.progress_of(teen, HllStageSignals.new(), 3)
	assert_float(arcs_only).is_equal_approx(6.0 / 19.0, 0.0001)


func test_arcs_are_counted_from_the_campaign_flags() -> void:
	var state := CampaignState.new()
	assert_int(HllStagePacing.arcs_done_in(teen, state)).is_equal(0)
	state.set_q(&"arc_first_crush", true)
	state.set_q(&"arc_rival_band", false)
	state.set_q(&"arc_not_a_teen_arc", true)
	assert_int(HllStagePacing.arcs_done_in(teen, state)).is_equal(1)
	HllStageSamples.finish_arcs(teen, state, 4)
	assert_int(HllStagePacing.arcs_done_in(teen, state)).is_equal(4)


func test_gains_never_go_below_zero() -> void:
	var before := HllStageSamples.signals(3.0, 5.0, 4.0, 2.0)
	var after := HllStageSamples.signals(2.0, 9.0, 1.0, 2.5)
	var gained := after.gained_since(before)
	assert_float(gained.milestones).is_equal(0.0)
	assert_float(gained.memories).is_equal(4.0)
	assert_float(gained.story).is_equal(0.0)
	assert_float(gained.mastery).is_equal(0.5)
