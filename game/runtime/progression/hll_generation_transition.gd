class_name HllGenerationTransition
extends RefCounted
## The one irreversible step of the game, done so it can be undone (D087).
##
## `begin` follows a fixed order and stops at the first problem:
##   1. check the finale is complete and the payload is a valid campaign payload;
##   2. archive: write the whole finished save to `<path>.gen<N>.archive`;
##   3. verify: read the archive back and compare its digest with the payload's;
##   4. build the next generation's payload and check it fits the save schema;
##   5. commit: write it over the save with the store's atomic write (the store keeps the
##      previous file as a backup), then read it back and check the generation.
## Nothing before step 5 touches the save, so a failure in steps 1 to 4 leaves the save
## exactly as it was. A failure in step 5 leaves the old save (atomic write) and the
## verified archive. `restore` puts an archived generation back as the save, after checking
## the archive against the digest the current save recorded for it. Archives are never
## deleted by the game. Personal files are not opened here.

enum Status {
	COMMITTED,
	NOT_READY,
	UNKNOWN_ENDING,
	INVALID_PAYLOAD,
	ARCHIVE_FAILED,
	VERIFY_FAILED,
	COMMIT_FAILED,
	RESTORED,
	NO_ARCHIVE,
	ARCHIVE_DAMAGED,
}

var store: HllSaveStore
var inheritance: HllInheritance
var ages: HllAgeRules


class Result:
	extends RefCounted
	var status: HllGenerationTransition.Status = HllGenerationTransition.Status.NOT_READY
	var message: String = ""
	var archive_path: String = ""
	var digest: String = ""
	## The payload now saved (committed or restored). Empty on a failure before the commit.
	var payload: Dictionary = {}

	func ok() -> bool:
		return (
			status == HllGenerationTransition.Status.COMMITTED
			or status == HllGenerationTransition.Status.RESTORED
		)


func _init(
	p_store: HllSaveStore = null, p_inheritance: HllInheritance = null, p_ages: HllAgeRules = null
) -> void:
	store = p_store if p_store != null else HllSaveStore.new()
	inheritance = p_inheritance if p_inheritance != null else HllInheritance.load_default()
	ages = p_ages if p_ages != null else HllAgeRules.load_default()


static func archive_path(path: String, generation: int) -> String:
	return "%s.gen%d.archive" % [path, generation]


## A digest of a payload as the save file holds it: the payload goes through the codec's own
## encode and decode, so the number forms match what a later read produces.
func digest_of(payload: Dictionary) -> String:
	var encoded := store.codec.encode(HllSaveCodec.KIND_CAMPAIGN, payload)
	if not encoded.ok():
		return ""
	var loaded := store.codec.decode(encoded.text.to_utf8_buffer(), HllSaveCodec.KIND_CAMPAIGN)
	return digest_of_loaded(loaded.payload) if loaded.ok() else ""


static func digest_of_loaded(payload: Dictionary) -> String:
	return JSON.stringify(HllSaveCodec.plain_data(payload), "", true).sha256_text()


func begin(path: String, payload: Dictionary, ending: StringName) -> Result:
	var out := Result.new()
	if not _start_is_allowed(out, payload, ending):
		return out
	var legacy := HllLegacy.from_dict(payload["legacy"])
	out.archive_path = archive_path(path, legacy.generation)
	if not _archive_and_verify(out, payload):
		return out
	var entry := {
		"generation": legacy.generation,
		"file": out.archive_path.get_file(),
		"digest": out.digest,
		"ending": String(ending),
		"day": int(payload["campaign"]["day_index"]),
	}
	var next := inheritance.next_payload(HllSaveCodec.plain_data(payload), ending, entry)
	var committed := store.write(path, HllSaveCodec.KIND_CAMPAIGN, next)
	if not committed.ok():
		return _fail(
			out, Status.COMMIT_FAILED, "the new save was not written: %s" % committed.message
		)
	var check := store.read(path, HllSaveCodec.KIND_CAMPAIGN)
	var next_generation := legacy.generation + 1
	if not check.ok() or int(check.payload["legacy"]["generation"]) != next_generation:
		var undone := restore(path, legacy.generation)
		return _fail(
			out, Status.COMMIT_FAILED, "the new save did not read back; %s" % undone.message
		)
	out.status = Status.COMMITTED
	out.payload = check.payload
	return out


## Puts the archive of `generation` back as the save. The archive must decode and, when the
## current save is readable and names it, match the digest recorded there. The save being
## replaced stays as `<path>.bak`.
func restore(path: String, generation: int) -> Result:
	var out := Result.new()
	var archive_file := archive_path(path, generation)
	out.archive_path = archive_file
	if not HllSaveStore.exists(archive_file):
		return _fail(out, Status.NO_ARCHIVE, "there is no archive of generation %d" % generation)
	var archived := store.read(archive_file, HllSaveCodec.KIND_CAMPAIGN)
	if not archived.ok():
		return _fail(
			out, Status.ARCHIVE_DAMAGED, "the archive cannot be read: %s" % archived.message
		)
	out.digest = digest_of_loaded(archived.payload)
	var current := store.read(path, HllSaveCodec.KIND_CAMPAIGN)
	if current.ok():
		for entry: Dictionary in (current.payload["legacy"] as Dictionary)["archives"]:
			if int(entry["generation"]) == generation and entry["digest"] != out.digest:
				return _fail(
					out, Status.ARCHIVE_DAMAGED, "the archive does not match its recorded digest"
				)
	var written := store.write(path, HllSaveCodec.KIND_CAMPAIGN, archived.payload)
	if not written.ok():
		return _fail(
			out, Status.COMMIT_FAILED, "the archive was not restored: %s" % written.message
		)
	out.status = Status.RESTORED
	out.payload = archived.payload
	return out


## Step 1: the data is valid, the ending is known, the payload fits the schema and the
## finale is done. On a refusal `out` says why.
func _start_is_allowed(out: Result, payload: Dictionary, ending: StringName) -> bool:
	var problem := _start_problem(payload, ending)
	if problem.is_empty():
		return true
	_fail(out, problem["status"], problem["message"])
	return false


func _start_problem(payload: Dictionary, ending: StringName) -> Dictionary:
	if not inheritance.is_valid() or not ages.is_valid():
		return {
			"status": Status.INVALID_PAYLOAD, "message": "the inheritance or aging data is invalid"
		}
	if not inheritance.has_ending(ending):
		return {"status": Status.UNKNOWN_ENDING, "message": "unknown ending '%s'" % ending}
	if digest_of(payload).is_empty():
		return {"status": Status.INVALID_PAYLOAD, "message": "the save does not fit its schema"}
	var not_ready := inheritance.readiness(HllSaveCodec.plain_data(payload), ages)
	if not not_ready.is_empty():
		return {"status": Status.NOT_READY, "message": not_ready}
	return {}


## Steps 2 and 3: write the archive, read it back and compare digests.
func _archive_and_verify(out: Result, payload: Dictionary) -> bool:
	out.digest = digest_of(payload)
	var written := store.write(out.archive_path, HllSaveCodec.KIND_CAMPAIGN, payload)
	if not written.ok():
		_fail(out, Status.ARCHIVE_FAILED, "archive not written: %s" % written.message)
		return false
	var read_back := store.read(out.archive_path, HllSaveCodec.KIND_CAMPAIGN)
	if (
		not read_back.ok()
		or read_back.recovered
		or digest_of_loaded(read_back.payload) != out.digest
	):
		_fail(out, Status.VERIFY_FAILED, "the archive does not match the save")
		return false
	return true


func _fail(out: Result, status: Status, message: String) -> Result:
	out.status = status
	out.message = message
	out.payload = {}
	return out
