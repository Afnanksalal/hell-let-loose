class_name HllBenchReport
extends RefCounted
## The benchmark report: its shape, how a list of frame times is summarized, how a report
## is compared with the committed baseline and how it is checked against the targets in
## HllPerfTargets. The runner that produces reports lives in tests/release.
##
## A report is a JSON object:
##   format, schema, build {build_id, ...}, machine {...}, headless (bool),
##   scenes {name: {frames, frame_ms {mean p50 p95 p99 max}, static_mb, video_mb, objects, nodes}},
##   coop {players, bytes ..., peak_window_bps, battle {...}, ...},
##   links {profile: {converged, converge_msec, bytes_to_clients, resyncs, ...}}
##
## Comparison measures a metric against the baseline's value times a ratio plus a slack:
## time (3x, 2 ms), memory (1.3x, 32 MB) and network (1.5x, 16 KiB). Network is looser
## because the co-op run follows real time, so the number of household updates varies a
## little between runs. Values that must not
## change at all (a battle's digest, whether a link converged) are compared exactly.

const FORMAT: String = "hll.benchmark"
const SCHEMA: int = 1
const MAX_BYTES: int = 1024 * 1024
const KIND_TIME: String = "time"
const KIND_MEMORY: String = "memory"
const KIND_NETWORK: String = "network"
const DEFAULT_TOLERANCE: Dictionary = {
	"time": {"ratio": 3.0, "slack": 2.0},
	"memory": {"ratio": 1.3, "slack": 32.0},
	"network": {"ratio": 1.5, "slack": 16384.0},
}
const FRAME_KEYS: Array[String] = ["mean", "p50", "p95", "p99", "max"]


## mean, p50, p95, p99 and max of `samples`, in the unit the samples are in.
static func summarize(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {"mean": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for value in sorted:
		total += value
	return {
		"mean": total / sorted.size(),
		"p50": percentile(sorted, 0.50),
		"p95": percentile(sorted, 0.95),
		"p99": percentile(sorted, 0.99),
		"max": sorted[sorted.size() - 1],
	}


## The nearest-rank percentile of an ascending list.
static func percentile(sorted: Array, fraction: float) -> float:
	if sorted.is_empty():
		return 0.0
	var rank := ceili(clampf(fraction, 0.0, 1.0) * sorted.size())
	return float(sorted[clampi(rank - 1, 0, sorted.size() - 1)])


static func empty_report(build: Dictionary, machine: Dictionary, headless: bool) -> Dictionary:
	return {
		"format": FORMAT,
		"schema": SCHEMA,
		"build": build,
		"machine": machine,
		"headless": headless,
		"scenes": {},
		"coop": {},
		"links": {},
	}


static func to_json(report: Dictionary) -> String:
	return JSON.stringify(report, "\t", true)


## The report in `text`, or an error: {"report": Dictionary, "error": String}.
static func parse(text: String) -> Dictionary:
	if text.length() > MAX_BYTES:
		return {"report": {}, "error": "report is too large"}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"report": {}, "error": "report is not valid JSON"}
	var problem := validate(json.data)
	if not problem.is_empty():
		return {"report": {}, "error": problem}
	return {"report": json.data, "error": ""}


## "" when `report` has the shape this class reads, else the first problem.
static func validate(report: Variant) -> String:
	if not report is Dictionary:
		return "report is not an object"
	var data: Dictionary = report
	if data.get("format") != FORMAT:
		return "format is not %s" % FORMAT
	if int(data.get("schema", 0)) != SCHEMA:
		return "unsupported schema"
	for key in ["build", "machine", "scenes", "coop", "links"]:
		if not data.get(key) is Dictionary:
			return "%s is missing" % key
	if not data.get("headless") is bool:
		return "headless is missing"
	var build: Dictionary = data["build"]
	if String(build.get("build_id", "")).is_empty():
		return "build.build_id is missing"
	var scenes: Dictionary = data["scenes"]
	if scenes.is_empty():
		return "no scene was measured"
	for name: String in scenes:
		var problem := _check_scene(name, scenes[name])
		if not problem.is_empty():
			return problem
	for name: String in data["links"]:
		if not (data["links"][name] is Dictionary and data["links"][name].has("converged")):
			return "link %s is malformed" % name
	return ""


## Every number that is compared by ratio: {name: {"value": float, "kind": String}}.
static func metrics(report: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var scenes: Dictionary = report.get("scenes", {})
	for name: String in scenes:
		var scene: Dictionary = scenes[name]
		for key in ["mean", "p95", "p99"]:
			_put(out, "scene.%s.frame_ms.%s" % [name, key], scene["frame_ms"][key], KIND_TIME)
		_put(out, "scene.%s.static_mb" % name, scene["static_mb"], KIND_MEMORY)
	var coop: Dictionary = report.get("coop", {})
	for key in ["bytes_host_sent", "bytes_clients_received", "peak_window_bytes"]:
		if coop.has(key):
			_put(out, "coop.%s" % key, coop[key], KIND_NETWORK)
	if coop.has("frame_ms"):
		_put(out, "coop.frame_ms.p95", coop["frame_ms"]["p95"], KIND_TIME)
	var links: Dictionary = report.get("links", {})
	for name: String in links:
		if links[name].has("bytes_to_clients"):
			_put(
				out,
				"links.%s.bytes_to_clients" % name,
				links[name]["bytes_to_clients"],
				KIND_NETWORK
			)
	return out


## Values that must be identical between two runs: {name: Variant}.
static func exact_values(report: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var battle: Dictionary = report.get("coop", {}).get("battle", {})
	for key in ["digest", "rounds", "outcome"]:
		if battle.has(key):
			out["coop.battle.%s" % key] = battle[key]
	var links: Dictionary = report.get("links", {})
	for name: String in links:
		out["links.%s.converged" % name] = links[name]["converged"]
	return out


## The regressions of `report` against `baseline`, one sentence each. Empty means none.
## `baseline.tolerance` (optional) replaces DEFAULT_TOLERANCE per kind.
static func compare(report: Dictionary, baseline: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	if bool(report.get("headless")) != bool(baseline.get("headless")):
		problems.append("report and baseline were measured in different modes (headless differs)")
		return problems
	var tolerance: Dictionary = DEFAULT_TOLERANCE.duplicate(true)
	tolerance.merge(baseline.get("tolerance", {}), true)
	var now := metrics(report)
	var before := metrics(baseline)
	for name: String in before:
		if not now.has(name):
			problems.append("%s is in the baseline but not in this report" % name)
			continue
		var kind: String = before[name]["kind"]
		var base_value: float = before[name]["value"]
		var limit := base_value * float(tolerance[kind]["ratio"]) + float(tolerance[kind]["slack"])
		var value: float = now[name]["value"]
		if value > limit:
			problems.append(
				(
					"%s regressed: %s against a baseline of %s (limit %s)"
					% [name, _num(value), _num(base_value), _num(limit)]
				)
			)
	var exact_now := exact_values(report)
	var exact_before := exact_values(baseline)
	for name: String in exact_before:
		if not exact_now.has(name) or exact_now[name] != exact_before[name]:
			problems.append(
				(
					"%s changed: %s, baseline %s"
					% [name, str(exact_now.get(name, "missing")), str(exact_before[name])]
				)
			)
	return problems


## Where the report misses the targets of HllPerfTargets, one sentence each.
static func check_targets(report: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	var headless := bool(report.get("headless"))
	var p95_limit := (
		HllPerfTargets.HEADLESS_FRAME_P95_MS if headless else HllPerfTargets.FRAME_P95_MS
	)
	var p99_limit := (
		HllPerfTargets.HEADLESS_FRAME_P99_MS if headless else HllPerfTargets.FRAME_P99_MS
	)
	var scenes: Dictionary = report.get("scenes", {})
	for name: String in scenes:
		var scene: Dictionary = scenes[name]
		_over(problems, "scene %s frame p95 (ms)" % name, scene["frame_ms"]["p95"], p95_limit)
		_over(problems, "scene %s frame p99 (ms)" % name, scene["frame_ms"]["p99"], p99_limit)
		_over(
			problems,
			"scene %s static memory (MB)" % name,
			scene["static_mb"],
			HllPerfTargets.STATIC_MEMORY_MB
		)
		if not headless:
			_over(
				problems,
				"scene %s video memory (MB)" % name,
				scene["video_mb"],
				HllPerfTargets.VIDEO_MEMORY_MB
			)
	var coop: Dictionary = report.get("coop", {})
	if coop.has("host_upload_bps"):
		_over(
			problems,
			"host upload (B/s)",
			coop["host_upload_bps"],
			HllPerfTargets.HOST_UPLOAD_AVG_BPS
		)
		_over(
			problems,
			"client download (B/s)",
			coop["client_download_bps"],
			HllPerfTargets.CLIENT_DOWNLOAD_AVG_BPS
		)
		_over(
			problems,
			"busiest one-second window (B/s)",
			coop["peak_window_bytes"],
			HllPerfTargets.PEAK_WINDOW_BPS
		)
	var links: Dictionary = report.get("links", {})
	for name: String in links:
		var target := HllPerfTargets.link(name)
		if target.is_empty():
			continue
		if not bool(links[name]["converged"]):
			problems.append("link %s: clients did not converge" % name)
		else:
			_over(
				problems,
				"link %s convergence (ms)" % name,
				links[name]["converge_msec"],
				target["converge_msec"]
			)
	return problems


static func _check_scene(name: String, scene: Variant) -> String:
	if not scene is Dictionary:
		return "scene %s is not an object" % name
	var frame: Variant = scene.get("frame_ms")
	if not frame is Dictionary:
		return "scene %s has no frame_ms" % name
	for key in FRAME_KEYS:
		if not (frame.get(key) is float or frame.get(key) is int):
			return "scene %s frame_ms.%s is not a number" % [name, key]
		if float(frame[key]) < 0.0 or is_nan(float(frame[key])):
			return "scene %s frame_ms.%s is negative" % [name, key]
	for key in ["static_mb", "video_mb", "frames", "objects", "nodes"]:
		if not (scene.get(key) is float or scene.get(key) is int):
			return "scene %s %s is not a number" % [name, key]
	if int(scene["frames"]) <= 0:
		return "scene %s measured no frames" % name
	return ""


static func _put(out: Dictionary, name: String, value: Variant, kind: String) -> void:
	out[name] = {"value": float(value), "kind": kind}


static func _over(problems: Array[String], what: String, value: Variant, limit: float) -> void:
	if float(value) > limit:
		problems.append("%s is %s, the target is %s" % [what, _num(float(value)), _num(limit)])


static func _num(value: float) -> String:
	return "%.2f" % value if absf(value) < 1000.0 else "%d" % roundi(value)
