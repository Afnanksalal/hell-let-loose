class_name HllBuildInfo
extends RefCounted
## Names the build that is running: the project version, the commit it was made from, the
## engine and the platform. Every benchmark report and every error log carries it, so a
## number or a crash can be tied to one build.
##
## The version is `application/config/version` in project.godot (a test keeps it equal to
## the VERSION file). The commit cannot be committed into its own commit, so it is stamped:
## the export job writes `res://build_info.json` before it exports, and a local run can set
## the `HLL_BUILD_COMMIT` environment variable. A build with neither is "unstamped".

const STAMP_PATH: String = "res://build_info.json"
const COMMIT_ENV: String = "HLL_BUILD_COMMIT"
const UNSTAMPED: String = "unstamped"
const COMMIT_PATTERN: String = "^[0-9a-f]{7,40}$"
const MAX_STAMP_BYTES: int = 4096
const SHORT_COMMIT_LENGTH: int = 9


## {build_id, version, commit, godot, platform, debug, renderer}.
static func current(stamp_path: String = STAMP_PATH) -> Dictionary:
	var version := String(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	var commit := commit_from(read_stamp(stamp_path), OS.get_environment(COMMIT_ENV))
	return {
		"build_id": make_id(version, commit),
		"version": version,
		"commit": commit,
		"godot": String(Engine.get_version_info().get("string", "")),
		"platform": OS.get_name(),
		"debug": OS.is_debug_build(),
		"renderer": String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")),
	}


## "0.1.0+a12b1f2c3" for a stamped build, "0.1.0+unstamped" otherwise.
static func make_id(version: String, commit: String) -> String:
	var short := commit
	if commit != UNSTAMPED:
		short = commit.substr(0, SHORT_COMMIT_LENGTH)
	return "%s+%s" % [version, short]


## The commit a stamp holds, then the environment's, then UNSTAMPED. A commit that is not
## lowercase hex is ignored, so a damaged stamp cannot put text into a report.
static func commit_from(stamp: Dictionary, env_commit: String) -> String:
	for candidate: String in [str(stamp.get("commit", "")), env_commit.strip_edges().to_lower()]:
		if is_commit(candidate):
			return candidate
	return UNSTAMPED


static func is_commit(text: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile(COMMIT_PATTERN)
	return pattern.search(text) != null


## The stamp file as a dictionary; empty when it is missing, too large or not a JSON object.
static func read_stamp(path: String = STAMP_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_STAMP_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	return json.data as Dictionary if json.data is Dictionary else {}
