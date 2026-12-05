extends GdUnitTestSuite
## Localization catalogues are untrusted files: parsed, bounded and checked.

const PATH := "user://test_locale.json"


func after_test() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)


func _json(overrides: Dictionary = {}) -> String:
	var data := {"format": "hll.locale", "language": "en", "strings": {"move.zap.name": "Zap"}}
	data.merge(overrides, true)
	return JSON.stringify(data)


func test_a_valid_catalogue_loads() -> void:
	var loaded := HllLocale.parse(_json())
	assert_bool(loaded.ok()).is_true()
	assert_str(String(loaded.locale.language)).is_equal("en")
	assert_str(loaded.locale.text("move.zap.name")).is_equal("Zap")
	assert_int(loaded.locale.size()).is_equal(1)


func test_a_catalogue_survives_a_round_trip() -> void:
	var locale := HllLocale.new()
	locale.set_strings(&"de", {"b.key": "Zwei", "a.key": "Eins \"zitiert\"\nZeile"})
	var again := HllLocale.parse(locale.to_json())
	assert_bool(again.ok()).is_true()
	assert_array(again.locale.keys()).is_equal(["a.key", "b.key"])
	assert_str(again.locale.text("a.key")).is_equal("Eins \"zitiert\"\nZeile")


func test_the_file_loader_reads_a_file_and_reports_a_missing_one() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(_json())
	file.close()
	assert_bool(HllLocale.load_file(PATH).ok()).is_true()
	var missing := HllLocale.load_file("user://no_such_locale.json")
	assert_bool(missing.ok()).is_false()
	assert_str(missing.error).contains("does not exist")


func test_the_shipped_base_catalogue_loads() -> void:
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	assert_str(loaded.error).is_empty()
	assert_int(loaded.locale.size()).is_greater(50)


func test_text_that_is_not_a_catalogue_is_refused() -> void:
	for raw: String in ["", "not json", "[]", "42", "null", "{}", "{\"format\": 1}"]:
		assert_bool(HllLocale.parse(raw).ok()).is_false()


func test_a_wrong_format_marker_or_missing_part_is_refused() -> void:
	assert_bool(HllLocale.parse(_json({"format": "other"})).ok()).is_false()
	assert_bool(HllLocale.parse(_json({"language": 5})).ok()).is_false()
	assert_bool(HllLocale.parse(_json({"strings": []})).ok()).is_false()
	assert_bool(HllLocale.parse(_json({"language": null})).ok()).is_false()


func test_a_bad_language_code_is_refused() -> void:
	for code: String in ["", "EN", "english", "e", "en_US", "en-", "../x"]:
		assert_bool(HllLocale.parse(_json({"language": code})).ok()).is_false()
	for code: String in ["en", "fr", "pt-BR", "zh-Hans"]:
		assert_bool(HllLocale.parse(_json({"language": code})).ok()).is_true()


func test_bad_keys_are_refused() -> void:
	for key: String in ["", "nodot", "Upper.case", "a..b", ".a", "a.", "has space.x", "x".repeat(200) + ".y"]:
		var loaded := HllLocale.parse(_json({"strings": {key: "t"}}))
		assert_bool(loaded.ok()).is_false()


func test_bad_texts_are_refused() -> void:
	assert_bool(HllLocale.parse(_json({"strings": {"a.b": 5}})).ok()).is_false()
	assert_bool(HllLocale.parse(_json({"strings": {"a.b": null}})).ok()).is_false()
	assert_bool(HllLocale.parse(_json({"strings": {"a.b": ["x"]}})).ok()).is_false()
	var long := "y".repeat(HllLocale.MAX_TEXT_LENGTH + 1)
	assert_bool(HllLocale.parse(_json({"strings": {"a.b": long}})).ok()).is_false()
	var edge := "y".repeat(HllLocale.MAX_TEXT_LENGTH)
	assert_bool(HllLocale.parse(_json({"strings": {"a.b": edge}})).ok()).is_true()


func test_an_oversized_catalogue_is_refused_before_parsing() -> void:
	var raw := "x".repeat(HllLocale.MAX_BYTES + 1)
	var loaded := HllLocale.parse(raw)
	assert_str(loaded.error).contains("too large")


func test_a_failed_set_changes_nothing() -> void:
	var locale := HllLocale.new()
	locale.set_strings(&"en", {"a.b": "kept"})
	assert_str(locale.set_strings(&"fr", {"BAD": "x"})).is_not_empty()
	assert_str(String(locale.language)).is_equal("en")
	assert_str(locale.text("a.b")).is_equal("kept")
