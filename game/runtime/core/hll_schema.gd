class_name HllSchema
extends RefCounted
## Checks untrusted plain data (what JSON can hold) against a declarative spec.
## `validate` returns "" when the value fits, or the first problem with its path,
## for example "$.campaign.day_index: must be at most 100000".
##
## Spec keys by "type":
##   bool
##   int      min, max. Whole numbers only; a float with no fraction counts (JSON
##            writes every number as a float).
##   number   min, max. Finite only.
##   string   min, max (length), pattern (a RegEx the text must match; anchor it
##            with ^ and $ to match the whole text).
##   array    items (spec), max (count), min.
##   dict     fields {name: spec}, required [names], strict (refuse other names), or
##            values (spec for every value), key_max (key length), max (entries).
##   value    Any plain data: scalars, arrays and dictionaries with string keys, at
##            most max_depth deep (default 4), max_items per container (default 128)
##            and max_string long (default 512).
##
## A spec is plain data too, so it can be reviewed and tested like the data it checks.

const MAX_SPEC_DEPTH: int = 16
const SAFE_INT: float = 9007199254740992.0
const DEFAULT_VALUE_DEPTH: int = 4
const DEFAULT_VALUE_ITEMS: int = 128
const DEFAULT_VALUE_STRING: int = 512

static var _patterns: Dictionary = {}


static func validate(value: Variant, spec: Dictionary, path: String = "$") -> String:
	return _check(value, spec, path, 0)


static func _check(value: Variant, spec: Dictionary, path: String, depth: int) -> String:
	if depth > MAX_SPEC_DEPTH:
		return "%s: nested too deeply" % path
	match String(spec.get("type", "")):
		"bool":
			return "" if value is bool else "%s: must be true or false" % path
		"int":
			return _check_int(value, spec, path)
		"number":
			return _check_number(value, spec, path)
		"string":
			return _check_string(value, spec, path)
		"array":
			return _check_array(value, spec, path, depth)
		"dict":
			return _check_dict(value, spec, path, depth)
		"value":
			return _check_plain(
				value,
				path,
				int(spec.get("max_depth", DEFAULT_VALUE_DEPTH)),
				int(spec.get("max_items", DEFAULT_VALUE_ITEMS)),
				int(spec.get("max_string", DEFAULT_VALUE_STRING))
			)
	return "%s: the spec has no valid type" % path


static func _check_int(value: Variant, spec: Dictionary, path: String) -> String:
	var number: float
	if value is int:
		number = float(value)
	elif value is float and is_finite(value) and value == floorf(value) and absf(value) < SAFE_INT:
		number = value
	else:
		return "%s: must be a whole number" % path
	return _check_range(number, spec, path)


static func _check_number(value: Variant, spec: Dictionary, path: String) -> String:
	if not (value is int or value is float) or not is_finite(float(value)):
		return "%s: must be a finite number" % path
	return _check_range(float(value), spec, path)


static func _check_range(number: float, spec: Dictionary, path: String) -> String:
	if spec.has("min") and number < float(spec["min"]):
		return "%s: must be at least %s" % [path, spec["min"]]
	if spec.has("max") and number > float(spec["max"]):
		return "%s: must be at most %s" % [path, spec["max"]]
	return ""


static func _check_string(value: Variant, spec: Dictionary, path: String) -> String:
	if not (value is String or value is StringName):
		return "%s: must be text" % path
	var text := String(value)
	if text.length() < int(spec.get("min", 0)):
		return "%s: text is too short" % path
	if spec.has("max") and text.length() > int(spec["max"]):
		return "%s: text is too long" % path
	if spec.has("pattern") and _pattern(String(spec["pattern"])).search(text) == null:
		return "%s: text has the wrong form" % path
	return ""


static func _check_array(value: Variant, spec: Dictionary, path: String, depth: int) -> String:
	if not value is Array:
		return "%s: must be a list" % path
	var list: Array = value
	if list.size() < int(spec.get("min", 0)):
		return "%s: list is too short" % path
	if spec.has("max") and list.size() > int(spec["max"]):
		return "%s: list is too long" % path
	if spec.has("items"):
		var item_spec: Dictionary = spec["items"]
		for i in list.size():
			var problem := _check(list[i], item_spec, "%s[%d]" % [path, i], depth + 1)
			if not problem.is_empty():
				return problem
	return ""


static func _check_dict(value: Variant, spec: Dictionary, path: String, depth: int) -> String:
	if not value is Dictionary:
		return "%s: must be an object" % path
	var data: Dictionary = value
	if spec.has("max") and data.size() > int(spec["max"]):
		return "%s: too many entries" % path
	for key: Variant in data:
		if not (key is String or key is StringName):
			return "%s: keys must be text" % path
		if spec.has("key_max") and String(key).length() > int(spec["key_max"]):
			return "%s: a key is too long" % path
	var fields: Dictionary = spec.get("fields", {})
	for name: String in spec.get("required", []):
		if not data.has(name):
			return "%s.%s: is required" % [path, name]
	if spec.get("strict", false):
		for key: Variant in data:
			if not fields.has(String(key)):
				return "%s.%s: is not allowed" % [path, key]
	for key: Variant in data:
		var name := String(key)
		var sub: Dictionary = {}
		if fields.has(name):
			sub = fields[name]
		elif spec.has("values"):
			sub = spec["values"]
		else:
			continue
		var problem := _check(data[key], sub, "%s.%s" % [path, name], depth + 1)
		if not problem.is_empty():
			return problem
	return ""


static func _check_plain(
	value: Variant, path: String, depth_left: int, max_items: int, max_string: int
) -> String:
	if value is bool or value is int:
		return ""
	if value is float:
		return "" if is_finite(value) else "%s: must be a finite number" % path
	if value is String or value is StringName:
		return "" if String(value).length() <= max_string else "%s: text is too long" % path
	if depth_left <= 0:
		return "%s: nested too deeply" % path
	if value is Array:
		var list: Array = value
		if list.size() > max_items:
			return "%s: list is too long" % path
		for i in list.size():
			var problem := _check_plain(
				list[i], "%s[%d]" % [path, i], depth_left - 1, max_items, max_string
			)
			if not problem.is_empty():
				return problem
		return ""
	if value is Dictionary:
		var data: Dictionary = value
		if data.size() > max_items:
			return "%s: too many entries" % path
		for key: Variant in data:
			if not (key is String or key is StringName) or String(key).length() > max_string:
				return "%s: keys must be short text" % path
			var problem := _check_plain(
				data[key], "%s.%s" % [path, key], depth_left - 1, max_items, max_string
			)
			if not problem.is_empty():
				return problem
		return ""
	return "%s: not plain data" % path


static func _pattern(source: String) -> RegEx:
	if not _patterns.has(source):
		_patterns[source] = RegEx.create_from_string(source)
	return _patterns[source]
