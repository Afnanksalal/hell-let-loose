class_name HllSaveStore
extends RefCounted
## Reads and writes save files safely. The text itself comes from HllSaveCodec.
##
## Writing (`write`):
##   1. the new save is encoded and checked against its schema;
##   2. it is written to `<path>.tmp` and read back and decoded, so a short or
##      damaged write is found before anything else is touched;
##   3. a valid current file is kept as `<path>.bak`; a damaged one is set aside as
##      `<path>.corrupt` (for a bug report) and the backup is left alone;
##   4. the temp file takes the place of the current file.
## A crash between steps leaves either the old file, or a backup and a valid temp
## file, and `read` finds them. A file written by a newer version of the game is
## never replaced, because replacing it would destroy progress this version cannot
## read.
##
## Reading (`read`) takes the first usable file of: current, temp, backup. A damaged
## or missing current file falls back to the others and says so in `recovered`. A file
## of the wrong kind or a newer version is reported as it is and never replaced by an
## older copy.

const TEMP_SUFFIX: String = ".tmp"
const BACKUP_SUFFIX: String = ".bak"
const CORRUPT_SUFFIX: String = ".corrupt"

var codec: HllSaveCodec


## What a write did.
class Written:
	extends RefCounted
	var error: Error = OK
	var message: String = ""

	func ok() -> bool:
		return error == OK


func _init(p_codec: HllSaveCodec = null) -> void:
	codec = p_codec if p_codec != null else HllSaveCodec.new()


## True when anything of this save exists, even if it is damaged.
static func exists(path: String) -> bool:
	for candidate in [path, path + BACKUP_SUFFIX, path + TEMP_SUFFIX]:
		if FileAccess.file_exists(candidate):
			return true
	return false


## Removes the save and every file kept beside it.
static func delete(path: String) -> void:
	for candidate in [path, path + BACKUP_SUFFIX, path + TEMP_SUFFIX, path + CORRUPT_SUFFIX]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)


func write(path: String, kind: StringName, payload: Dictionary) -> Written:
	var encoded := codec.encode(kind, payload)
	if not encoded.ok():
		return _written(ERR_INVALID_DATA, encoded.error)
	var bytes := encoded.text.to_utf8_buffer()
	var current := _read_file(path, kind)
	if (
		current.status == HllSaveCodec.Status.UNSUPPORTED
		or current.status == HllSaveCodec.Status.WRONG_KIND
	):
		return _written(ERR_FILE_UNRECOGNIZED, "will not replace this file: %s" % current.message)
	var made := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if made != OK and not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return _written(made, "cannot create the save folder")
	var temp := path + TEMP_SUFFIX
	var staged := _stage(temp, kind, bytes)
	if staged.error != OK:
		return staged
	return _swap_in(temp, path, current)


## Keeps the current save as the backup and puts the staged file in its place. On a
## failure the temporary file is removed and the game keeps a save it can read.
func _swap_in(temp: String, path: String, current: HllSaveCodec.Loaded) -> Written:
	if FileAccess.file_exists(path):
		var kept := _keep_current(path, current)
		if kept != OK:
			DirAccess.remove_absolute(temp)
			return _written(kept, "cannot keep the previous save")
	var moved := DirAccess.rename_absolute(temp, path)
	if moved != OK:
		# The previous save is safe in the backup; put it back so the game still has one.
		if not FileAccess.file_exists(path) and FileAccess.file_exists(path + BACKUP_SUFFIX):
			DirAccess.copy_absolute(path + BACKUP_SUFFIX, path)
		DirAccess.remove_absolute(temp)
		return _written(moved, "cannot put the new save in place")
	return _written(OK, "")


## Writes the new file next to the save and reads it back. On a failure the temporary file
## is removed and the answer says why.
func _stage(temp: String, kind: StringName, bytes: PackedByteArray) -> Written:
	var stored := _store(temp, bytes)
	if stored != OK:
		DirAccess.remove_absolute(temp)
		return _written(stored, "cannot write the temporary file")
	var check := _read_file(temp, kind)
	if not check.ok():
		DirAccess.remove_absolute(temp)
		return _written(ERR_FILE_CORRUPT, "the file did not read back: %s" % check.message)
	return _written(OK, "")


func read(path: String, kind: StringName) -> HllSaveCodec.Loaded:
	var main := _read_file(path, kind)
	if main.ok():
		main.source = &"main"
		return main
	if (
		main.status == HllSaveCodec.Status.UNSUPPORTED
		or main.status == HllSaveCodec.Status.WRONG_KIND
	):
		return main
	var fallbacks: Array[Array] = [[path + TEMP_SUFFIX, &"temp"], [path + BACKUP_SUFFIX, &"backup"]]
	var first_bad: HllSaveCodec.Loaded = main
	for entry in fallbacks:
		var other := _read_file(entry[0], kind)
		if other.ok():
			other.source = entry[1]
			other.recovered = main.status != HllSaveCodec.Status.MISSING
			if other.recovered:
				other.message = (
					"the save was unusable (%s); loaded the %s" % [main.message, entry[1]]
				)
			return other
		if (
			first_bad.status == HllSaveCodec.Status.MISSING
			and other.status != HllSaveCodec.Status.MISSING
		):
			first_bad = other
	return first_bad


func _read_file(path: String, kind: StringName) -> HllSaveCodec.Loaded:
	var out := HllSaveCodec.Loaded.new()
	out.kind = kind
	if not FileAccess.file_exists(path):
		out.status = HllSaveCodec.Status.MISSING
		out.message = "no save file"
		return out
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		out.status = HllSaveCodec.Status.IO_ERROR
		out.message = "cannot open the file (%s)" % error_string(FileAccess.get_open_error())
		return out
	var length := file.get_length()
	if length > HllSaveCodec.max_bytes(kind):
		out.status = HllSaveCodec.Status.TOO_LARGE
		out.message = "file is larger than %d bytes" % HllSaveCodec.max_bytes(kind)
		return out
	var bytes := file.get_buffer(length)
	if file.get_error() != OK and file.get_error() != ERR_FILE_EOF:
		out.status = HllSaveCodec.Status.IO_ERROR
		out.message = "cannot read the file"
		return out
	return codec.decode(bytes, kind)


## Keeps the current file as the backup, or sets it aside when it is damaged.
func _keep_current(path: String, current: HllSaveCodec.Loaded) -> Error:
	var backup := path + BACKUP_SUFFIX
	if current.ok():
		if FileAccess.file_exists(backup):
			DirAccess.remove_absolute(backup)
		return DirAccess.rename_absolute(path, backup)
	var aside := path + CORRUPT_SUFFIX
	if FileAccess.file_exists(aside):
		DirAccess.remove_absolute(aside)
	return DirAccess.rename_absolute(path, aside)


static func _store(path: String, bytes: PackedByteArray) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(bytes)
	file.flush()
	var err := file.get_error()
	file.close()
	return err


static func _written(error: Error, message: String) -> Written:
	var out := Written.new()
	out.error = error
	out.message = message
	return out
