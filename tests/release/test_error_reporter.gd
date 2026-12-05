extends GdUnitTestSuite
## The local error log: header with the build, bounded size, rotation, and the engine hook.

const DIR: String = "user://test_error_logs"

var _reporter: HllErrorReporter


func before_test() -> void:
	_clear()
	_reporter = HllErrorReporter.new()


func after_test() -> void:
	_reporter.close()
	_clear()


func _clear() -> void:
	if not DirAccess.dir_exists_absolute(DIR):
		return
	for name in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute("%s/%s" % [DIR, name])
	DirAccess.remove_absolute(DIR)


func _entry(message: String = "boom") -> Dictionary:
	return {
		"kind": "script error",
		"message": message,
		"source": "res://game/x.gd",
		"line": 12,
		"function": "run",
		"backtrace": "run (x.gd:12)\nmain (y.gd:3)",
	}


func _text() -> String:
	_reporter.close()
	return FileAccess.get_file_as_string(_reporter.path)


func test_the_log_starts_with_the_build_id() -> void:
	var build := {"build_id": "0.1.0+abcdef123", "version": "0.1.0", "commit": "abcdef123"}
	assert_int(_reporter.start(build, "t1", DIR)).is_equal(OK)
	assert_bool(_reporter.is_open()).is_true()
	var text := _text()
	assert_str(text).contains("build_id: 0.1.0+abcdef123")
	assert_str(text).contains("commit: abcdef123")


func test_an_error_is_written_with_where_it_happened() -> void:
	_reporter.start({"build_id": "b"}, "t2", DIR)
	assert_bool(_reporter.record(_entry("bad thing"))).is_true()
	var text := _text()
	assert_str(text).contains("[1] script error: bad thing")
	assert_str(text).contains("at res://game/x.gd:12 in run")
	assert_str(text).contains("main (y.gd:3)")


func test_a_missing_field_does_not_stop_the_log() -> void:
	_reporter.start({}, "t3", DIR)
	assert_bool(_reporter.record({})).is_true()
	assert_bool(_reporter.record({"line": "not a number", "message": null})).is_true()
	assert_int(_reporter.entries_written).is_equal(2)


func test_a_record_before_start_is_refused() -> void:
	assert_bool(_reporter.record(_entry())).is_false()
	assert_bool(_reporter.is_open()).is_false()


func test_too_many_errors_are_counted_not_written() -> void:
	_reporter.start({}, "t4", DIR)
	for i in HllErrorReporter.MAX_ENTRIES + 25:
		_reporter.record(_entry("n%d" % i))
	assert_int(_reporter.entries_written).is_equal(HllErrorReporter.MAX_ENTRIES)
	assert_int(_reporter.entries_dropped).is_equal(25)
	var text := _text()
	assert_str(text).contains("further errors in this run are not logged")
	assert_int(text.count("further errors in this run")).is_equal(1)


func test_one_huge_error_cannot_grow_the_file_without_bound() -> void:
	_reporter.start({}, "t5", DIR)
	for i in 60:
		_reporter.record(_entry("x".repeat(100000)))
	var size := FileAccess.get_file_as_bytes(_reporter.path).size()
	assert_int(size).is_less(HllErrorReporter.MAX_BYTES + 4 * HllErrorReporter.MAX_FIELD_LENGTH)


func test_old_logs_are_removed_so_only_a_few_remain() -> void:
	for i in 9:
		var run := HllErrorReporter.new()
		assert_int(run.start({}, "run%02d" % i, DIR)).is_equal(OK)
		run.close()
	var logs := HllErrorReporter.list_logs(DIR)
	assert_int(logs.size()).is_equal(HllErrorReporter.KEEP_FILES)
	assert_str(logs[-1]).contains("run08")
	assert_bool(logs.any(func(name: String) -> bool: return name.contains("run00"))).is_false()


func test_a_file_name_cannot_escape_the_log_folder() -> void:
	assert_int(_reporter.start({}, "../../evil name", DIR)).is_equal(OK)
	assert_str(_reporter.path).starts_with(DIR + "/")
	assert_bool(_reporter.path.contains("..")).is_false()


func test_the_engine_hook_forwards_an_error_with_its_backtrace() -> void:
	_reporter.start({"build_id": "hook"}, "t6", DIR)
	var logger := HllErrorLogger.new(_reporter)
	var none: Array[ScriptBacktrace] = []
	logger._log_error("fn", "res://a.gd", 7, "code text", "", false, Logger.ERROR_TYPE_SCRIPT, none)
	logger._log_error(
		"fn2", "res://b.gd", 9, "c", "reason text", false, Logger.ERROR_TYPE_ERROR, none
	)
	var text := _text()
	assert_str(text).contains("script error: code text")
	assert_str(text).contains("error: reason text")
	assert_str(text).contains("at res://b.gd:9 in fn2")


func test_error_kinds_have_names() -> void:
	assert_str(HllErrorLogger.kind_name(Logger.ERROR_TYPE_WARNING)).is_equal("warning")
	assert_str(HllErrorLogger.kind_name(Logger.ERROR_TYPE_SHADER)).is_equal("shader error")
	assert_str(HllErrorLogger.kind_name(999)).is_equal("error")


func test_the_autoload_runs_and_has_a_log_for_this_run() -> void:
	var diagnostics: HllDiagnostics = get_tree().root.get_node("Diagnostics")
	assert_bool(diagnostics.reporter.is_open()).is_true()
	assert_str(diagnostics.reporter.path).starts_with("user://logs/")
	assert_str(String(diagnostics.build["build_id"])).starts_with(
		String(ProjectSettings.get_setting("application/config/version"))
	)
