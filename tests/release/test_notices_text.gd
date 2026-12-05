extends GdUnitTestSuite
## The engine notice text that goes next to every build.


func test_the_notice_names_the_engine_and_carries_its_license() -> void:
	var notice := HllNotices.engine_notice()
	assert_str(notice).starts_with("Godot Engine 4.7")
	assert_str(notice).contains("Permission is hereby granted")
	assert_str(notice).contains("Components of the engine")
	assert_str(notice).contains("License texts")


func test_the_notice_lists_bundled_components() -> void:
	var notice := HllNotices.engine_notice()
	assert_str(notice).contains("FreeType")
	assert_int(notice.length()).is_greater(50000)


func test_the_flag_is_recognized_only_when_given() -> void:
	assert_bool(HllNotices.requested(PackedStringArray(["--print-notices"]))).is_true()
	assert_bool(HllNotices.requested(PackedStringArray(["--smoke-test"]))).is_false()
	assert_bool(HllNotices.requested(PackedStringArray())).is_false()
