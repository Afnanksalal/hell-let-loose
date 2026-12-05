extends GdUnitTestSuite
## Runs the real benchmark in its quick form: real scenes, a real co-op night over loopback
## sockets and the replay over lossy links. It checks the report's shape and what must be
## true of any run; it does not check how fast the run was.

var _report: Dictionary = {}


func _ensure() -> void:
	if not _report.is_empty():
		return
	var benchmark := HllBenchmark.new(get_tree())
	benchmark.quick = true
	benchmark.frames = 12
	benchmark.day_seconds = 1.0
	_report = await benchmark.run(self)


func test_the_report_has_the_report_shape_and_names_the_build() -> void:
	await _ensure()
	assert_str(HllBenchReport.validate(_report)).is_empty()
	assert_str(_report["build"]["build_id"]).starts_with(
		String(ProjectSettings.get_setting("application/config/version"))
	)
	assert_bool(_report["quick"]).is_true()


func test_every_measured_scene_ran_its_frames() -> void:
	await _ensure()
	var scenes: Dictionary = _report["scenes"]
	assert_array(scenes.keys()).contains_exactly_in_any_order(["title", "night_battle"])
	for name: String in scenes:
		assert_int(scenes[name]["frames"]).is_equal(12)
		assert_float(scenes[name]["static_mb"]).is_greater(1.0)
		assert_int(scenes[name]["scene_nodes"]).is_greater(1)


func test_the_co_op_night_ran_with_the_target_party_and_finished_its_battle() -> void:
	await _ensure()
	var coop: Dictionary = _report["coop"]
	assert_str(String(coop.get("error", ""))).is_empty()
	assert_int(coop["players"]).is_equal(HllPerfTargets.TARGET_PARTY_SIZE)
	assert_bool(coop["battle"]["finished"]).is_true()
	assert_int(coop["battle"]["rounds"]).is_greater(0)
	assert_int(coop["requests_rejected"]).is_equal(0)
	assert_int(coop["bytes_host_sent"]).is_greater(0)
	assert_int(coop["bytes_clients_received"]).is_greater(0)


func test_the_night_is_the_same_battle_every_time() -> void:
	await _ensure()
	var again := HllBenchmark.new(get_tree())
	again.quick = true
	again.frames = 6
	again.day_seconds = 0.5
	var second := await again.run(self)
	assert_str(second["coop"]["battle"]["digest"]).is_equal(_report["coop"]["battle"]["digest"])
	assert_int(second["coop"]["battle"]["rounds"]).is_equal(_report["coop"]["battle"]["rounds"])


func test_every_link_profile_was_replayed_and_the_clients_caught_up() -> void:
	await _ensure()
	var links: Dictionary = _report["links"]
	assert_int(links.size()).is_equal(HllPerfTargets.LINKS.size())
	for name: String in links:
		assert_bool(links[name]["converged"]).is_true()
		assert_int(links[name]["updates"]).is_greater(0)
		assert_int(links[name]["bytes_to_clients"]).is_greater(0)
	assert_int(links["bad"]["dropped"]).is_greater_equal(links["good"]["dropped"])


func test_the_report_can_be_written_and_read_back() -> void:
	await _ensure()
	var parsed := HllBenchReport.parse(HllBenchReport.to_json(_report))
	assert_str(parsed["error"]).is_empty()
	assert_array(HllBenchReport.compare(parsed["report"], _report)).is_empty()
