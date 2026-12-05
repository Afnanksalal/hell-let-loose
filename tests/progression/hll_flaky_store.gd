class_name HllFlakyStore
extends HllSaveStore
## A store whose writes to chosen paths fail or leave a damaged file, to test failure between
## the steps of a generation change.

var fail_suffixes: Array[String] = []
var writes: Array[String] = []
var corrupt_after_write: Array[String] = []


func write(path: String, kind: StringName, payload: Dictionary) -> HllSaveStore.Written:
	for suffix in fail_suffixes:
		if path.ends_with(suffix):
			var failed := HllSaveStore.Written.new()
			failed.error = ERR_FILE_CANT_WRITE
			failed.message = "disk full"
			return failed
	writes.append(path)
	var done := super.write(path, kind, payload)
	for suffix in corrupt_after_write.duplicate():
		if path.ends_with(suffix):
			corrupt_after_write.erase(suffix)
			FileAccess.open(path, FileAccess.WRITE).store_string("{ damaged")
	return done
