class_name HllErrorLogger
extends Logger
## The engine hook. Godot calls `_log_error` for every engine error, script error and
## `push_error`, on whatever thread raised it; this forwards each to an HllErrorReporter,
## which locks. Registered with `OS.add_logger` by HllDiagnostics.

var reporter: HllErrorReporter


func _init(p_reporter: HllErrorReporter) -> void:
	reporter = p_reporter


static func kind_name(error_type: int) -> String:
	match error_type:
		Logger.ERROR_TYPE_ERROR:
			return "error"
		Logger.ERROR_TYPE_WARNING:
			return "warning"
		Logger.ERROR_TYPE_SCRIPT:
			return "script error"
		Logger.ERROR_TYPE_SHADER:
			return "shader error"
	return "error"


func _log_error(
	function: String,
	file: String,
	line: int,
	code: String,
	rationale: String,
	_editor_notify: bool,
	error_type: int,
	script_backtraces: Array[ScriptBacktrace]
) -> void:
	var backtrace: Array[String] = []
	for trace in script_backtraces:
		backtrace.append(trace.format())
	(
		reporter
		. record(
			{
				"kind": kind_name(error_type),
				"message": rationale if not rationale.is_empty() else code,
				"source": file,
				"line": line,
				"function": function,
				"backtrace": "\n".join(backtrace),
			}
		)
	)
