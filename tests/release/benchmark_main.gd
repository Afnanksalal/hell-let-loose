extends Node
## Command-line entry of the benchmark. Run it with a fixed frame rate so each frame
## simulates 1/60 s:
##
##   godot --headless --fixed-fps 60 --path . res://tests/release/benchmark.tscn -- \
##     --out=reports/benchmark.json --baseline=releases/performance/baseline.json --targets
##
## Options (after `--`):
##   --out=PATH        write the report there (default user://benchmark.json)
##   --baseline=PATH   fail (exit 1) on a regression against this report
##   --targets         fail (exit 1) when a number misses HllPerfTargets
##   --frames=N        measured frames per scene (default 240)
##   --day=SECONDS     length of the co-op day (default 10)
## Exit codes: 0 pass, 1 regression or missed target, 2 the benchmark could not run.

const DEFAULT_OUT: String = "user://benchmark.json"


func _ready() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var benchmark := HllBenchmark.new(get_tree())
	benchmark.frames = int(_option(args, "--frames", str(HllBenchScenes.MEASURED_FRAMES)))
	benchmark.day_seconds = float(_option(args, "--day", str(HllBenchCoop.DAY_SECONDS)))
	var report := await benchmark.run(self)
	var out_path := _option(args, "--out", DEFAULT_OUT)
	var out_dir := out_path.get_base_dir()
	if not out_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(out_dir)
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		printerr("BENCH cannot write %s" % out_path)
		get_tree().quit(2)
		return
	file.store_string(HllBenchReport.to_json(report))
	file.close()
	var problems: Array[String] = []
	var shape := HllBenchReport.validate(report)
	if not shape.is_empty():
		problems.append("report: " + shape)
	if (report["coop"] as Dictionary).has("error"):
		problems.append("co-op night: " + String(report["coop"]["error"]))
	_print_summary(report)
	var baseline_path := _option(args, "--baseline", "")
	if not baseline_path.is_empty():
		problems.append_array(_regressions(report, baseline_path))
	if "--targets" in args:
		problems.append_array(HllBenchReport.check_targets(report))
	for problem in problems:
		print("BENCH FAIL %s" % problem)
	print("BENCH report %s" % ProjectSettings.globalize_path(out_path))
	if problems.is_empty():
		print("BENCH PASS")
	get_tree().quit(0 if problems.is_empty() else 1)


func _regressions(report: Dictionary, baseline_path: String) -> Array[String]:
	var parsed := HllBenchReport.parse(FileAccess.get_file_as_string(baseline_path))
	if not String(parsed["error"]).is_empty():
		return ["baseline %s: %s" % [baseline_path, parsed["error"]]]
	return HllBenchReport.compare(report, parsed["report"])


func _print_summary(report: Dictionary) -> void:
	var build: Dictionary = report["build"]
	print("BENCH build %s headless=%s" % [build["build_id"], report["headless"]])
	var scenes: Dictionary = report["scenes"]
	for name: String in scenes:
		var frame: Dictionary = scenes[name]["frame_ms"]
		print(
			(
				"BENCH scene %s mean=%.2fms p95=%.2fms p99=%.2fms max=%.2fms static=%.1fMB"
				% [
					name,
					frame["mean"],
					frame["p95"],
					frame["p99"],
					frame["max"],
					scenes[name]["static_mb"]
				]
			)
		)
	var coop: Dictionary = report["coop"]
	if not coop.has("error"):
		print(
			(
				"BENCH coop players=%d seconds=%.1f host_sent=%d clients_received=%d "
				+ (
					"peak_window=%d battle=%s rounds=%d"
					% [
						coop["players"],
						coop["seconds"],
						coop["bytes_host_sent"],
						coop["bytes_clients_received"],
						coop["peak_window_bytes"],
						coop["battle"]["outcome"],
						coop["battle"]["rounds"],
					]
				)
			)
		)
	var links: Dictionary = report["links"]
	for name: String in links:
		print(
			(
				"BENCH link %s converged=%s in %dms resyncs=%d bytes_to_clients=%d"
				% [
					name,
					links[name]["converged"],
					links[name]["converge_msec"],
					links[name]["resyncs"],
					links[name]["bytes_to_clients"]
				]
			)
		)


static func _option(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with(key + "="):
			return arg.trim_prefix(key + "=")
	return fallback
