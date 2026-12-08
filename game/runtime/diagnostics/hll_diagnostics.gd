class_name HllDiagnostics
extends Node
## Autoload `Diagnostics`: names the build and starts the local error log before any other
## script runs. Every engine and script error from then on goes to the log with the build id.

## The build this run belongs to (HllBuildInfo.current).
var build: Dictionary = {}
var reporter: HllErrorReporter = HllErrorReporter.new()

var _logger: HllErrorLogger = null


func _enter_tree() -> void:
	if HllNotices.requested(OS.get_cmdline_user_args()):
		print(HllNotices.engine_notice())
		get_tree().quit.call_deferred()
		return
	build = HllBuildInfo.current()
	var clock := Time.get_datetime_string_from_system(true).replace(":", "")
	var started := reporter.start(build, "%s-%d" % [clock, OS.get_process_id()])
	if started != OK:
		return
	_logger = HllErrorLogger.new(reporter)
	OS.add_logger(_logger)


func _exit_tree() -> void:
	if _logger != null:
		OS.remove_logger(_logger)
		_logger = null
	reporter.close()
