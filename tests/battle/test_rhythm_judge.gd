extends GdUnitTestSuite
## Judge windows, accuracy and live chart runs.


func test_window_edges() -> void:
	assert_int(HllRhythmJudge.grade_for_delta(0.045)).is_equal(HllRhythmJudge.Grade.PERFECT)
	assert_int(HllRhythmJudge.grade_for_delta(-0.045)).is_equal(HllRhythmJudge.Grade.PERFECT)
	assert_int(HllRhythmJudge.grade_for_delta(0.046)).is_equal(HllRhythmJudge.Grade.GOOD)
	assert_int(HllRhythmJudge.grade_for_delta(0.090)).is_equal(HllRhythmJudge.Grade.GOOD)
	assert_int(HllRhythmJudge.grade_for_delta(0.091)).is_equal(HllRhythmJudge.Grade.OK)
	assert_int(HllRhythmJudge.grade_for_delta(0.140)).is_equal(HllRhythmJudge.Grade.OK)
	assert_int(HllRhythmJudge.grade_for_delta(0.141)).is_equal(HllRhythmJudge.Grade.MISS)


func test_accuracy_all_perfect_and_all_miss() -> void:
	var notes: Array = [1.0, 2.0, 3.0]
	var perfect := HllRhythmJudge.judge_chart(notes, [1.0, 2.01, 2.99])
	assert_float(perfect["accuracy"]).is_equal_approx(1.0, 0.0001)
	assert_bool(perfect["crit"]).is_true()
	var none := HllRhythmJudge.judge_chart(notes, [])
	assert_float(none["accuracy"]).is_equal_approx(0.0, 0.0001)
	assert_bool(none["full_combo"]).is_false()


func test_mixed_accuracy_and_combo() -> void:
	var notes: Array = [1.0, 2.0, 3.0, 4.0]
	var result := HllRhythmJudge.judge_chart(notes, [1.0, 2.08, 3.12])
	# perfect 1.0, good 0.75, ok 0.4, miss 0.0
	assert_float(result["accuracy"]).is_equal_approx((1.0 + 0.75 + 0.4) / 4.0, 0.0001)
	assert_int(result["max_combo"]).is_equal(3)
	assert_bool(result["crit"]).is_false()


func test_lane_must_match() -> void:
	var result := HllRhythmJudge.judge_chart([1.0], [1.0], [0], [2])
	assert_int(result["grades"][0]).is_equal(HllRhythmJudge.Grade.MISS)


func test_one_hit_cannot_clear_two_notes() -> void:
	var result := HllRhythmJudge.judge_chart([1.0, 1.05], [1.02])
	(
		assert_int(
			result["perfect_count"] + (1 if result["grades"].has(HllRhythmJudge.Grade.MISS) else 0)
		)
		. is_equal(2)
	)


func test_chart_run_press_and_miss() -> void:
	var chart: Array = [{"beat": 0.0, "lane": 1}, {"beat": 1.0, "lane": 2}]
	var run := HllChartRun.new(chart, 0.5, 4.0)
	assert_float(run.times[0]).is_equal_approx(2.0, 0.0001)
	assert_dict(run.press(1, 1.0)).is_empty()
	var hit := run.press(1, 2.02)
	assert_int(hit["grade"]).is_equal(HllRhythmJudge.Grade.PERFECT)
	assert_array(run.update(2.6)).is_empty()
	assert_array(run.update(3.0)).contains_exactly([1])
	assert_bool(run.is_finished()).is_true()
	assert_int(run.max_combo).is_equal(1)
	assert_float(run.result()["accuracy"]).is_equal_approx(0.5, 0.0001)
