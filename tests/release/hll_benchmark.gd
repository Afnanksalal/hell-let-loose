class_name HllBenchmark
extends RefCounted
## Runs the whole benchmark and returns the report (see HllBenchReport). `quick` shortens
## every part so a test can check the report's shape in a few seconds; a quick report is
## not a measurement and is never compared with the baseline.

var quick: bool = false
var frames: int = HllBenchScenes.MEASURED_FRAMES
var day_seconds: float = HllBenchCoop.DAY_SECONDS

var _tree: SceneTree


func _init(tree: SceneTree) -> void:
	_tree = tree


static func machine() -> Dictionary:
	var memory := OS.get_memory_info()
	var gpu := RenderingServer.get_video_adapter_name()
	return {
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": OS.get_processor_name(),
		"logical_cores": OS.get_processor_count(),
		"gpu": gpu,
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"gpu_driver":
		(
			String(OS.get_video_adapter_driver_info()[1])
			if OS.get_video_adapter_driver_info().size() > 1
			else ""
		),
		"ram_mb": roundi(float(memory.get("physical", 0)) / HllBenchScenes.MB),
		"display_driver": DisplayServer.get_name(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name(),
		"is_reference_gpu": gpu.contains("1650"),
	}


func run(parent: Node) -> Dictionary:
	var headless := DisplayServer.get_name() == "headless"
	var report := HllBenchReport.empty_report(HllBuildInfo.current(), machine(), headless)
	report["quick"] = quick
	var scenes := HllBenchScenes.new(_tree)
	if quick:
		scenes.scene_names = ["title", "night_battle"]
	report["scenes"] = await scenes.run(
		parent, frames, 5 if quick else HllBenchScenes.WARMUP_FRAMES
	)
	var coop := HllBenchCoop.new(_tree)
	report["coop"] = await coop.run(parent, day_seconds, quick)
	if not (report["coop"] as Dictionary).has("error"):
		report["links"] = HllBenchLinks.new().run(coop.trace, HllPerfTargets.TARGET_PARTY_SIZE - 1)
	return report
