class_name HllLocale
extends RefCounted
## One language's strings, read from a JSON catalogue:
## {"format": "hll.locale", "language": "en", "strings": {"move.binky_blast.name": "..."}}
##
## Catalogues are untrusted input. They are size-capped and every key and text is
## checked. A key that is missing is not an error at lookup time: `text` returns the
## fallback the caller passes (the authored text), and `HllRegistry.check_locale`
## reports what is missing before it matters.

const FORMAT: String = "hll.locale"
const MAX_BYTES: int = 4 * 1024 * 1024
const MAX_STRINGS: int = 50000
const MAX_TEXT_LENGTH: int = 4096
const MAX_KEY_LENGTH: int = 160
const KEY_PATTERN: String = "^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)+$"
const LANGUAGE_PATTERN: String = "^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$"
## The language the authored Resources are written in.
const BASE_LANGUAGE: StringName = &"en"
const DIR: String = "res://game/data/locale/"

var language: StringName = BASE_LANGUAGE

var _strings: Dictionary = {}


## What loading produced: a catalogue, or the reason there is none.
class Loaded:
	extends RefCounted
	var locale: HllLocale
	var error: String = ""

	func ok() -> bool:
		return locale != null


func has(key: String) -> bool:
	return _strings.has(key)


## The text for `key`, or `fallback` when the catalogue does not have it.
func text(key: String, fallback: String = "") -> String:
	return String(_strings.get(key, fallback))


## All keys, sorted.
func keys() -> Array[String]:
	var out: Array[String] = []
	for key: String in _strings:
		out.append(key)
	out.sort()
	return out


func size() -> int:
	return _strings.size()


## Builds a catalogue from strings that are already in memory. Returns the problem
## ("" when fine). Used by tests and by `to_json`.
func set_strings(p_language: StringName, strings: Dictionary) -> String:
	var problem := _check(String(p_language), strings)
	if not problem.is_empty():
		return problem
	language = p_language
	_strings = strings.duplicate()
	return ""


func to_json() -> String:
	return JSON.stringify(
		{"format": FORMAT, "language": String(language), "strings": _strings}, "\t", true
	)


static func parse(raw: String) -> Loaded:
	var out := Loaded.new()
	if raw.length() > MAX_BYTES:
		out.error = "catalogue is too large"
		return out
	var json := JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary:
		out.error = "catalogue is not a JSON object"
		return out
	var data: Dictionary = json.data
	var marker: Variant = data.get("format")
	if not marker is String or marker != FORMAT:
		out.error = "catalogue has the wrong format marker"
		return out
	var lang: Variant = data.get("language")
	var strings: Variant = data.get("strings")
	if not lang is String or not strings is Dictionary:
		out.error = "catalogue needs a language and strings"
		return out
	var locale := HllLocale.new()
	var problem := locale.set_strings(StringName(lang as String), strings)
	if not problem.is_empty():
		out.error = problem
		return out
	out.locale = locale
	return out


static func load_file(path: String) -> Loaded:
	var out := Loaded.new()
	if not FileAccess.file_exists(path):
		out.error = "catalogue does not exist"
		return out
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		out.error = "catalogue cannot be opened"
		return out
	if file.get_length() > MAX_BYTES:
		out.error = "catalogue is too large"
		return out
	return parse(file.get_as_text())


static func path_for(p_language: StringName) -> String:
	return DIR + "%s.json" % p_language


static func _check(p_language: String, strings: Dictionary) -> String:
	var lang_re := RegEx.create_from_string(LANGUAGE_PATTERN)
	if not lang_re.search(p_language):
		return "language code is not valid"
	if strings.size() > MAX_STRINGS:
		return "catalogue has too many strings"
	var key_re := RegEx.create_from_string(KEY_PATTERN)
	for key: Variant in strings:
		if not key is String or (key as String).length() > MAX_KEY_LENGTH:
			return "a key is not valid"
		if not key_re.search(key as String):
			return "key '%s' is not valid" % key
		var value: Variant = strings[key]
		if not value is String:
			return "text for '%s' is not a string" % key
		if (value as String).length() > MAX_TEXT_LENGTH:
			return "text for '%s' is too long" % key
	return ""
