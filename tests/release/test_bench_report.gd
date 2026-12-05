extends GdUnitTestSuite
## The benchmark report format: summaries, validation, comparison with a baseline and the
## target check. These run on invented reports, so they are fast and exact.


func _scene(p95: float = 1.0, static_mb: float = 100.0) -> Dictionary:
	return {
		"frames": 100,
		"frame_ms":
		{"mean": p95 / 2.0, "p50": p95 / 2.0, "p95": p95, "p99": p95 * 1.2, "max": p95 * 2.0},
		"static_mb": static_mb,
		"video_mb": 10.0,
		"objects": 5,
		"nodes": 5,
	}


func _report(headless: bool = true) -> Dictionary:
	var report := HllBenchReport.empty_report({"build_id": "0.1.0+abc1234"}, {"cpu": "x"}, headless)
	report["scenes"] = {"title": _scene(), "battle": _scene(2.0, 150.0)}
	report["coop"] = {
		"players": 4,
		"bytes_host_sent": 600000,
		"bytes_clients_received": 600000,
		"peak_window_bytes": 100000,
		"host_upload_bps": 60000.0,
		"client_download_bps": 20000.0,
		"frame_ms": {"mean": 1.0, "p50": 1.0, "p95": 3.0, "p99": 4.0, "max": 9.0},
		"battle": {"digest": "abc", "rounds": 4, "outcome": "won"},
	}
	report["links"] = {
		"good": {"converged": true, "converge_msec": 60, "bytes_to_clients": 100000},
		"poor": {"converged": true, "converge_msec": 1800, "bytes_to_clients": 120000},
	}
	return report


func test_summarize_uses_nearest_rank_percentiles() -> void:
	var samples: Array[float] = []
	for i in range(1, 101):
		samples.append(float(i))
	var summary := HllBenchReport.summarize(samples)
	assert_float(summary["p50"]).is_equal(50.0)
	assert_float(summary["p95"]).is_equal(95.0)
	assert_float(summary["p99"]).is_equal(99.0)
	assert_float(summary["max"]).is_equal(100.0)
	assert_float(summary["mean"]).is_equal_approx(50.5, 0.0001)


func test_summarize_handles_empty_and_single_samples() -> void:
	var none: Array[float] = []
	assert_float(HllBenchReport.summarize(none)["p99"]).is_equal(0.0)
	var one: Array[float] = [7.5]
	var summary := HllBenchReport.summarize(one)
	assert_float(summary["p95"]).is_equal(7.5)
	assert_float(summary["mean"]).is_equal(7.5)


func test_summarize_does_not_reorder_the_callers_samples() -> void:
	var samples: Array[float] = [3.0, 1.0, 2.0]
	HllBenchReport.summarize(samples)
	assert_array(samples).is_equal([3.0, 1.0, 2.0])


func test_a_good_report_validates_and_round_trips_through_json() -> void:
	assert_str(HllBenchReport.validate(_report())).is_empty()
	var parsed := HllBenchReport.parse(HllBenchReport.to_json(_report()))
	assert_str(parsed["error"]).is_empty()
	assert_str(parsed["report"]["build"]["build_id"]).is_equal("0.1.0+abc1234")


func test_a_report_that_is_not_the_right_shape_is_refused() -> void:
	var cases: Array[Callable] = [
		func(r: Dictionary) -> void: r.erase("scenes"),
		func(r: Dictionary) -> void: r["scenes"] = {},
		func(r: Dictionary) -> void: r["format"] = "other",
		func(r: Dictionary) -> void: r["schema"] = 99,
		func(r: Dictionary) -> void: r["build"] = {},
		func(r: Dictionary) -> void: r.erase("headless"),
		func(r: Dictionary) -> void: r["scenes"]["title"]["frame_ms"].erase("p95"),
		func(r: Dictionary) -> void: r["scenes"]["title"]["frame_ms"]["p95"] = -1.0,
		func(r: Dictionary) -> void: r["scenes"]["title"]["frame_ms"]["p95"] = "fast",
		func(r: Dictionary) -> void: r["scenes"]["title"]["frames"] = 0,
		func(r: Dictionary) -> void: r["scenes"]["title"] = 5,
		func(r: Dictionary) -> void: r["links"]["good"] = {},
	]
	for mutate in cases:
		var report := _report()
		mutate.call(report)
		assert_str(HllBenchReport.validate(report)).is_not_empty()
	assert_str(HllBenchReport.validate("text")).is_not_empty()
	assert_str(HllBenchReport.validate(null)).is_not_empty()


func test_parse_refuses_damaged_and_oversized_text() -> void:
	assert_str(HllBenchReport.parse("{not json")["error"]).is_not_empty()
	assert_str(HllBenchReport.parse("[1]")["error"]).is_not_empty()
	(
		assert_str(HllBenchReport.parse("x".repeat(HllBenchReport.MAX_BYTES + 1))["error"])
		. is_not_empty()
	)
	assert_dict(HllBenchReport.parse("")["report"]).is_empty()


func test_an_identical_report_has_no_regressions() -> void:
	assert_array(HllBenchReport.compare(_report(), _report())).is_empty()


func test_a_small_change_is_inside_the_tolerance() -> void:
	var report := _report()
	report["scenes"]["title"]["frame_ms"]["p95"] = 2.5
	report["scenes"]["battle"]["static_mb"] = 170.0
	report["coop"]["bytes_host_sent"] = 800000
	assert_array(HllBenchReport.compare(report, _report())).is_empty()


func test_a_large_slowdown_is_a_regression() -> void:
	var report := _report()
	report["scenes"]["battle"]["frame_ms"]["p95"] = 30.0
	var problems := HllBenchReport.compare(report, _report())
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("scene.battle.frame_ms.p95 regressed")


func test_more_memory_and_more_traffic_are_regressions() -> void:
	var report := _report()
	report["scenes"]["title"]["static_mb"] = 400.0
	report["coop"]["bytes_host_sent"] = 3000000
	report["links"]["poor"]["bytes_to_clients"] = 900000
	var problems := HllBenchReport.compare(report, _report())
	assert_int(problems.size()).is_equal(3)


func test_a_metric_missing_from_the_report_is_reported() -> void:
	var report := _report()
	report["scenes"].erase("battle")
	var problems := HllBenchReport.compare(report, _report())
	assert_bool(problems.any(func(p: String) -> bool: return p.contains("scene.battle"))).is_true()


func test_a_changed_battle_or_a_link_that_stops_converging_is_a_regression() -> void:
	var report := _report()
	report["coop"]["battle"]["digest"] = "different"
	report["links"]["poor"]["converged"] = false
	var problems := HllBenchReport.compare(report, _report())
	assert_int(problems.size()).is_equal(2)


func test_reports_from_different_modes_are_not_compared() -> void:
	var problems := HllBenchReport.compare(_report(false), _report(true))
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("different modes")


func test_the_baseline_may_set_its_own_tolerance() -> void:
	var baseline := _report()
	baseline["tolerance"] = {"time": {"ratio": 1.0, "slack": 0.0}}
	var report := _report()
	report["scenes"]["title"]["frame_ms"]["p95"] = 1.5
	assert_int(HllBenchReport.compare(report, baseline).size()).is_equal(1)


func test_a_report_inside_the_targets_has_no_misses() -> void:
	assert_array(HllBenchReport.check_targets(_report())).is_empty()


func test_each_target_is_enforced() -> void:
	var report := _report(false)
	report["scenes"]["title"]["frame_ms"]["p95"] = 20.0
	report["scenes"]["title"]["video_mb"] = 900.0
	report["scenes"]["battle"]["static_mb"] = 900.0
	report["coop"]["host_upload_bps"] = 900000.0
	report["links"]["poor"]["converge_msec"] = 9000
	report["links"]["good"]["converged"] = false
	var problems := HllBenchReport.check_targets(report)
	for needle in [
		"frame p95", "video memory", "static memory", "host upload", "link poor", "link good"
	]:
		assert_bool(problems.any(func(p: String) -> bool: return p.contains(needle))).is_true()


func test_headless_uses_the_cpu_only_frame_limit() -> void:
	var report := _report(true)
	report["scenes"]["title"]["frame_ms"]["p95"] = 10.0
	(
		assert_bool(
			HllBenchReport.check_targets(report).any(
				func(p: String) -> bool: return p.contains("frame p95")
			)
		)
		. is_true()
	)
	(
		assert_array(
			HllBenchReport.check_targets(_report(false)).filter(
				func(p: String) -> bool: return p.contains("frame p95")
			)
		)
		. is_empty()
	)


func test_the_link_targets_name_every_profile_once() -> void:
	var seen: Dictionary = {}
	for entry in HllPerfTargets.LINKS:
		assert_bool(seen.has(entry["name"])).is_false()
		seen[entry["name"]] = true
		assert_int(int(entry["converge_msec"])).is_greater(0)
	assert_dict(HllPerfTargets.link("poor")).is_not_empty()
	assert_dict(HllPerfTargets.link("nope")).is_empty()
