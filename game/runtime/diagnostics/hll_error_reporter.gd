class_name HllErrorReporter
extends RefCounted
## Writes a local error log: one file per run in `user://logs/`, a header that names the
## build, then one block per engine or script error. Nothing is sent anywhere; a player
## who reports a problem attaches the file by hand (see docs/release/save-recovery.md).
##
## The log is bounded. A run stops writing after `MAX_ENTRIES` errors or `MAX_BYTES` bytes
## and says so once, so an error in a loop cannot fill the disk. Old files are removed so
## that `KEEP_FILES` remain. A native crash (a fault inside the engine) cannot be caught
## from script; the engine's own `user://logs/godot.log` is the record for that.
##
## `record` is the whole interface for the engine hook (HllErrorLogger) and for tests.

const DIR: String = "user://logs"
const FILE_PREFIX: String = "hll-errors-"
const MAX_ENTRIES: int = 200
const MAX_BYTES: int = 262144
const KEEP_FILES: int = 5
const MAX_FIELD_LENGTH: int = 2000

var path: String = ""
var entries_written: int = 0
var entries_dropped: int = 0

var _file: FileAccess = null
var _bytes: int = 0
var _mutex: Mutex = Mutex.new()
var _truncated: bool = false


## The log files in `dir`, oldest first.
static func list_logs(dir: String = DIR) -> Array[String]:
	var found: Array[String] = []
	for name in DirAccess.get_files_at(dir):
		if name.begins_with(FILE_PREFIX) and name.ends_with(".log"):
			found.append(name)
	found.sort()
	return found


## One entry as the lines the log holds.
static func format_entry(index: int, entry: Dictionary) -> String:
	var lines: Array[String] = [
		"[%d] %s: %s" % [index, _clip(entry.get("kind", "error")), _clip(entry.get("message", ""))],
		(
			"    at %s:%s in %s"
			% [
				_clip(entry.get("source", "?")),
				str(entry.get("line", 0)),
				_clip(entry.get("function", "?")),
			]
		),
	]
	var backtrace := _clip(entry.get("backtrace", ""))
	if not backtrace.is_empty():
		lines.append("    backtrace:")
		for line in backtrace.split("\n"):
			lines.append("      " + line)
	return "\n".join(lines) + "\n"


static func format_header(build: Dictionary) -> String:
	var lines: Array[String] = [
		"Hell Let Loose error log",
		"build_id: %s" % _clip(build.get("build_id", "unknown")),
		"version: %s" % _clip(build.get("version", "unknown")),
		"commit: %s" % _clip(build.get("commit", "unknown")),
		"godot: %s" % _clip(build.get("godot", "unknown")),
		"platform: %s" % _clip(build.get("platform", "unknown")),
		"debug_build: %s" % str(build.get("debug", false)),
		"renderer: %s" % _clip(build.get("renderer", "unknown")),
		"",
	]
	return "\n".join(lines)


static func _clip(value: Variant) -> String:
	var text := str(value)
	if text.length() > MAX_FIELD_LENGTH:
		return text.substr(0, MAX_FIELD_LENGTH) + "..."
	return text


## Opens a new log in `dir`. `stamp` is made part of the file name so two runs in the same
## second do not collide. Returns OK or why no log could be opened.
func start(build: Dictionary, stamp: String, dir: String = DIR) -> Error:
	_mutex.lock()
	var result := _start(build, stamp, dir)
	_mutex.unlock()
	return result


func is_open() -> bool:
	return _file != null


## Adds one error: {kind, message, source, line, function, backtrace}. Text fields are cut
## to `MAX_FIELD_LENGTH`. Returns true when it was written.
func record(entry: Dictionary) -> bool:
	_mutex.lock()
	var written := _record(entry)
	_mutex.unlock()
	return written


func close() -> void:
	_mutex.lock()
	if _file != null:
		_file.close()
		_file = null
	_mutex.unlock()


func _start(build: Dictionary, stamp: String, dir: String) -> Error:
	if _file != null:
		_file.close()
		_file = null
	var made := DirAccess.make_dir_recursive_absolute(dir)
	if made != OK:
		return made
	_prune(dir)
	var safe_stamp := stamp.validate_filename().replace(" ", "_").replace("..", "_")
	path = "%s/%s%s.log" % [dir, FILE_PREFIX, safe_stamp]
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return FileAccess.get_open_error()
	entries_written = 0
	entries_dropped = 0
	_truncated = false
	var header := format_header(build)
	_bytes = header.to_utf8_buffer().size()
	_file.store_string(header)
	_file.flush()
	return OK


func _record(entry: Dictionary) -> bool:
	if _file == null:
		return false
	if entries_written >= MAX_ENTRIES or _bytes >= MAX_BYTES:
		entries_dropped += 1
		if not _truncated:
			_truncated = true
			_file.store_string("-- further errors in this run are not logged --\n")
			_file.flush()
		return false
	var text := format_entry(entries_written + 1, entry)
	_bytes += text.to_utf8_buffer().size()
	_file.store_string(text)
	_file.flush()
	entries_written += 1
	return true


## Deletes the oldest logs so that, with the one about to be written, KEEP_FILES remain.
func _prune(dir: String) -> void:
	var logs := list_logs(dir)
	while logs.size() >= KEEP_FILES:
		DirAccess.remove_absolute("%s/%s" % [dir, logs[0]])
		logs.remove_at(0)
