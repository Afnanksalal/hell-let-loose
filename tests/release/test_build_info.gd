extends GdUnitTestSuite
## The build id every report and error log carries.

const STAMP: String = "user://test_build_stamp.json"


func after_test() -> void:
	if FileAccess.file_exists(STAMP):
		DirAccess.remove_absolute(STAMP)


func _write(text: String) -> void:
	var file := FileAccess.open(STAMP, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_project_version_equals_the_version_file() -> void:
	var file_version := FileAccess.get_file_as_string("res://VERSION").strip_edges()
	assert_str(String(ProjectSettings.get_setting("application/config/version"))).is_equal(
		file_version
	)


func test_a_stamped_commit_is_shortened_into_the_id() -> void:
	assert_str(HllBuildInfo.make_id("0.1.0", "a12b1f2c3d4e5f60718293a4b5c6d7e8f9012345")).is_equal(
		"0.1.0+a12b1f2c3"
	)


func test_an_unstamped_build_says_so() -> void:
	assert_str(HllBuildInfo.make_id("0.1.0", HllBuildInfo.UNSTAMPED)).is_equal("0.1.0+unstamped")
	assert_str(HllBuildInfo.commit_from({}, "")).is_equal(HllBuildInfo.UNSTAMPED)


func test_the_stamp_wins_over_the_environment() -> void:
	assert_str(HllBuildInfo.commit_from({"commit": "abcdef1"}, "1234567")).is_equal("abcdef1")
	assert_str(HllBuildInfo.commit_from({}, " 1234567\n")).is_equal("1234567")


func test_a_damaged_commit_is_ignored() -> void:
	for bad: Variant in [
		"", "xyz", "ABCDEF1", "abc", "abcdef1; rm -rf", 12345, null, "a".repeat(41)
	]:
		assert_str(HllBuildInfo.commit_from({"commit": bad}, "")).is_equal(HllBuildInfo.UNSTAMPED)


func test_the_stamp_file_is_read_and_a_bad_one_is_empty() -> void:
	_write('{"commit": "abcdef12"}')
	assert_str(HllBuildInfo.read_stamp(STAMP).get("commit")).is_equal("abcdef12")
	for bad in ["not json", "[1, 2]", "", "{" + " ".repeat(HllBuildInfo.MAX_STAMP_BYTES) + "}"]:
		_write(bad)
		assert_dict(HllBuildInfo.read_stamp(STAMP)).is_empty()
	assert_dict(HllBuildInfo.read_stamp("user://no_such_stamp.json")).is_empty()


func test_current_names_the_running_build() -> void:
	_write('{"commit": "abcdef123456"}')
	var info := HllBuildInfo.current(STAMP)
	assert_str(info["build_id"]).is_equal("%s+abcdef123" % info["version"])
	assert_str(info["godot"]).starts_with("4.7")
	assert_str(info["platform"]).is_not_empty()
