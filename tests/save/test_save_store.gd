# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## Writing and reading save files: atomic replace, backup, recovery and refusals.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const PLAYER := HllSaveCodec.KIND_PLAYER
const PATH := "user://test_store/save.json"

var _store: HllSaveStore


func before_test() -> void:
	_store = HllSaveStore.new()
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	HllSaveStore.delete(PATH)


func after_test() -> void:
	HllSaveStore.delete(PATH)


func _payload(day: int) -> Dictionary:
	var body := HllSaveSamples.payload()
	body["campaign"]["day_index"] = day
	return body


func _day_on_disk(path: String = PATH) -> int:
	var loaded := _store.read(path, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	return int(loaded.payload["campaign"]["day_index"])


func _write_day(day: int) -> void:
	assert_int(_store.write(PATH, CAMPAIGN, _payload(day)).error).is_equal(OK)


# --- happy path --------------------------------------------------------------


func test_a_first_write_creates_only_the_save() -> void:
	_write_day(1)
	assert_bool(FileAccess.file_exists(PATH)).is_true()
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.TEMP_SUFFIX)).is_false()
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.BACKUP_SUFFIX)).is_false()
	assert_int(_day_on_disk()).is_equal(1)
	assert_str(String(_store.read(PATH, CAMPAIGN).source)).is_equal("main")


func test_the_second_write_keeps_the_first_as_a_backup() -> void:
	_write_day(1)
	_write_day(2)
	assert_int(_day_on_disk()).is_equal(2)
	var backup := HllSaveCodec.new().decode(
		HllSaveSamples.read_bytes(PATH + HllSaveStore.BACKUP_SUFFIX), CAMPAIGN
	)
	assert_int(backup.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(int(backup.payload["campaign"]["day_index"])).is_equal(1)
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.TEMP_SUFFIX)).is_false()


func test_many_writes_keep_exactly_one_backup_of_the_last_good_save() -> void:
	for day in range(1, 8):
		_write_day(day)
	assert_int(_day_on_disk()).is_equal(7)
	var backup := _store.codec.decode(
		HllSaveSamples.read_bytes(PATH + HllSaveStore.BACKUP_SUFFIX), CAMPAIGN
	)
	assert_int(int(backup.payload["campaign"]["day_index"])).is_equal(6)


func test_exists_and_delete_cover_every_file_of_a_save() -> void:
	assert_bool(HllSaveStore.exists(PATH)).is_false()
	_write_day(1)
	_write_day(2)
	assert_bool(HllSaveStore.exists(PATH)).is_true()
	HllSaveSamples.write_bytes(PATH + HllSaveStore.CORRUPT_SUFFIX, "x".to_utf8_buffer())
	HllSaveStore.delete(PATH)
	assert_bool(HllSaveStore.exists(PATH)).is_false()
	for suffix in [
		"", HllSaveStore.BACKUP_SUFFIX, HllSaveStore.TEMP_SUFFIX, HllSaveStore.CORRUPT_SUFFIX
	]:
		assert_bool(FileAccess.file_exists(PATH + suffix)).is_false()


func test_a_missing_save_is_reported_as_missing() -> void:
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.MISSING)
	assert_bool(loaded.recovered).is_false()


# --- a write that cannot be trusted never replaces a save -----------------------


func test_an_invalid_payload_is_refused_and_the_old_save_survives() -> void:
	_write_day(3)
	var body := _payload(4)
	body["campaign"]["day_index"] = -1
	var written := _store.write(PATH, CAMPAIGN, body)
	assert_int(written.error).is_equal(ERR_INVALID_DATA)
	assert_str(written.message).contains("schema")
	assert_int(_day_on_disk()).is_equal(3)
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.TEMP_SUFFIX)).is_false()


func test_a_save_from_a_newer_version_is_never_replaced() -> void:
	var body := JSON.stringify(HllSaveCodec.plain_data(_payload(9)), "", true)
	var newer := HllSaveSamples.envelope("campaign", body, HllSaveCodec.CURRENT_VERSION + 1)
	HllSaveSamples.write_bytes(PATH, newer)
	var written := _store.write(PATH, CAMPAIGN, _payload(1))
	assert_int(written.error).is_equal(ERR_FILE_UNRECOGNIZED)
	assert_array(HllSaveSamples.read_bytes(PATH)).is_equal(newer)
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.BACKUP_SUFFIX)).is_false()
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.TEMP_SUFFIX)).is_false()


func test_a_file_of_another_kind_is_never_replaced() -> void:
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.encode_player())
	assert_int(_store.write(PATH, CAMPAIGN, _payload(1)).error).is_equal(ERR_FILE_UNRECOGNIZED)
	assert_int(_store.read(PATH, PLAYER).status).is_equal(HllSaveCodec.Status.OK)


func test_a_newer_save_is_reported_not_swapped_for_an_older_backup() -> void:
	_write_day(1)
	_write_day(2)
	var body := JSON.stringify(HllSaveCodec.plain_data(_payload(9)), "", true)
	HllSaveSamples.write_bytes(PATH, HllSaveSamples.envelope("campaign", body, 99))
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.UNSUPPORTED)
	assert_bool(loaded.recovered).is_false()


# --- recovery ----------------------------------------------------------------


func test_a_damaged_save_falls_back_to_the_backup() -> void:
	_write_day(1)
	_write_day(2)
	HllSaveSamples.write_bytes(PATH, "{ this is not a save".to_utf8_buffer())
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.recovered).is_true()
	assert_str(String(loaded.source)).is_equal("backup")
	assert_str(loaded.message).contains("backup")
	assert_int(int(loaded.payload["campaign"]["day_index"])).is_equal(1)


func test_a_bit_flip_in_the_save_is_caught_and_recovered() -> void:
	_write_day(1)
	_write_day(2)
	var bytes := HllSaveSamples.read_bytes(PATH)
	bytes[bytes.size() / 2] ^= 0x01
	HllSaveSamples.write_bytes(PATH, bytes)
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_bool(loaded.recovered).is_true()


func test_a_missing_save_with_a_backup_loads_the_backup() -> void:
	_write_day(1)
	_write_day(2)
	DirAccess.remove_absolute(PATH)
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_str(String(loaded.source)).is_equal("backup")
	assert_int(int(loaded.payload["campaign"]["day_index"])).is_equal(1)


func test_a_crash_between_the_two_renames_loses_nothing() -> void:
	# The previous save was moved to the backup and the new one is complete in the
	# temp file, but it never took the place of the save.
	_write_day(1)
	var new_text := _store.codec.encode(CAMPAIGN, _payload(2)).text
	HllSaveSamples.write_bytes(PATH + HllSaveStore.TEMP_SUFFIX, new_text.to_utf8_buffer())
	DirAccess.rename_absolute(PATH, PATH + HllSaveStore.BACKUP_SUFFIX)
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_str(String(loaded.source)).is_equal("temp")
	assert_int(int(loaded.payload["campaign"]["day_index"])).is_equal(2)
	# The next write carries on from there.
	_write_day(3)
	assert_int(_day_on_disk()).is_equal(3)


func test_a_half_written_temp_file_is_ignored_while_the_save_is_good() -> void:
	_write_day(1)
	HllSaveSamples.write_bytes(
		PATH + HllSaveStore.TEMP_SUFFIX, '{"format": "hll.sa'.to_utf8_buffer()
	)
	assert_int(_day_on_disk()).is_equal(1)
	_write_day(2)
	assert_int(_day_on_disk()).is_equal(2)
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.TEMP_SUFFIX)).is_false()


func test_a_damaged_save_is_set_aside_and_the_backup_is_kept() -> void:
	_write_day(1)
	_write_day(2)
	var damaged := "{ broken".to_utf8_buffer()
	HllSaveSamples.write_bytes(PATH, damaged)
	_write_day(3)
	assert_int(_day_on_disk()).is_equal(3)
	assert_array(HllSaveSamples.read_bytes(PATH + HllSaveStore.CORRUPT_SUFFIX)).is_equal(damaged)
	var backup := _store.codec.decode(
		HllSaveSamples.read_bytes(PATH + HllSaveStore.BACKUP_SUFFIX), CAMPAIGN
	)
	assert_int(int(backup.payload["campaign"]["day_index"])).is_equal(1)


func test_when_everything_is_damaged_the_first_failure_is_reported() -> void:
	_write_day(1)
	_write_day(2)
	HllSaveSamples.write_bytes(PATH, "nope".to_utf8_buffer())
	HllSaveSamples.write_bytes(PATH + HllSaveStore.BACKUP_SUFFIX, "also nope".to_utf8_buffer())
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.CORRUPT)
	assert_dict(loaded.payload).is_empty()
	assert_bool(loaded.recovered).is_false()


func test_a_bad_save_with_a_missing_main_reports_the_backup_problem() -> void:
	HllSaveSamples.write_bytes(PATH + HllSaveStore.BACKUP_SUFFIX, "nope".to_utf8_buffer())
	assert_int(_store.read(PATH, CAMPAIGN).status).is_equal(HllSaveCodec.Status.CORRUPT)


func test_an_oversized_file_is_refused_without_reading_it() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([123]))
	file.seek(HllSaveCodec.MAX_CAMPAIGN_BYTES + 10)
	file.store_8(0)
	file.close()
	var loaded := _store.read(PATH, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.TOO_LARGE)


func test_an_oversized_file_is_set_aside_by_the_next_write() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.seek(HllSaveCodec.MAX_CAMPAIGN_BYTES + 10)
	file.store_8(0)
	file.close()
	_write_day(1)
	assert_int(_day_on_disk()).is_equal(1)
	assert_bool(FileAccess.file_exists(PATH + HllSaveStore.CORRUPT_SUFFIX)).is_true()


# --- campaign and personal data stay apart -------------------------------------


func test_campaign_and_player_files_are_independent() -> void:
	var player_path := "user://test_store/player.json"
	HllSaveStore.delete(player_path)
	_write_day(5)
	var player := HllSaveSamples.player()
	assert_int(player.save(player_path)).is_equal(OK)
	assert_int(_day_on_disk()).is_equal(5)
	var back := HllPlayerData.load_or_default(player_path)
	assert_str(back.display_name).is_equal("Ana")
	assert_array(back.unlocked).is_equal([&"hat_party", &"sock_stripe"])
	assert_int(_store.read(player_path, CAMPAIGN).status).is_equal(HllSaveCodec.Status.WRONG_KIND)
	assert_int(_store.read(PATH, PLAYER).status).is_equal(HllSaveCodec.Status.WRONG_KIND)
	HllSaveStore.delete(player_path)


func test_a_missing_or_damaged_player_file_gives_a_default_player() -> void:
	var path := "user://test_store/player_missing.json"
	HllSaveStore.delete(path)
	assert_str(HllPlayerData.load_or_default(path).display_name).is_equal(
		HllPlayerData.DEFAULT_NAME
	)
	HllSaveSamples.write_bytes(path, "garbage".to_utf8_buffer())
	var loaded := HllPlayerData.load_result(path)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.CORRUPT)
	assert_str(HllPlayerData.load_or_default(path).display_name).is_equal(
		HllPlayerData.DEFAULT_NAME
	)
	HllSaveStore.delete(path)


func test_player_data_with_a_name_too_long_is_not_saved() -> void:
	var path := "user://test_store/player_long.json"
	var player := HllPlayerData.new()
	player.display_name = "n".repeat(HllPlayerData.MAX_NAME_LENGTH + 1)
	assert_int(player.save(path)).is_equal(ERR_INVALID_DATA)
	assert_bool(FileAccess.file_exists(path)).is_false()


func test_unlocks_are_validated_and_do_not_repeat() -> void:
	var player := HllPlayerData.new()
	assert_bool(player.unlock(&"hat_party")).is_true()
	assert_bool(player.unlock(&"hat_party")).is_false()
	assert_bool(player.unlock(&"Bad Id")).is_false()
	assert_bool(player.is_unlocked(&"hat_party")).is_true()
	assert_bool(player.is_unlocked(&"other")).is_false()
	for i in HllPlayerData.MAX_UNLOCKS:
		player.unlock(StringName("u%d" % i))
	assert_int(player.unlocked.size()).is_equal(HllPlayerData.MAX_UNLOCKS)
	assert_bool(player.unlock(&"one_more")).is_false()
