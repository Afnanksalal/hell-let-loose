class_name HllRegistry
extends RefCounted
## Every authored Resource, found by a stable (kind, id) pair instead of a file path.
##
## A kind is declared once with the script class its Resources must have, an optional
## reference extractor and an optional text extractor. Resources are added with `add`
## or read from a directory with `scan_dir`. Nothing depends on the order of the
## files or of the calls: an id used twice in a kind is a conflict, and a conflicting
## id is dropped for every Resource that claims it, so the same data always gives
## the same registry and the same problem list.
##
## `validate` lists every problem as a sorted list of strings: unreadable files,
## wrong classes, bad or mismatching ids, conflicts and references to ids that do
## not exist. An empty list means the content is consistent.
##
## Reference extractor: Callable(resource) -> Array[Dictionary], each
## {"kind": StringName, "id": StringName, "field": String}.
## Text extractor: Callable(resource) -> Dictionary of localization field -> source
## text. The field becomes the last part of the key, see `loc_key`.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const MAX_FILES_PER_DIR: int = 2000

var _specs: Dictionary = {}
## kind -> {id -> Entry}
var _entries: Dictionary = {}
## kind -> {id -> Array[String] of paths that claim it}
var _conflicts: Dictionary = {}
var _problems: Array[String] = []
var _id_pattern: RegEx


## One registered Resource.
class Entry:
	extends RefCounted
	var kind: StringName = &""
	var id: StringName = &""
	var resource: Resource
	var path: String = ""


func _init() -> void:
	_id_pattern = RegEx.new()
	_id_pattern.compile(ID_PATTERN)


## Declares a kind. `script_class` is the global class name its Resources must have.
func declare(
	kind: StringName,
	script_class: StringName,
	references: Callable = Callable(),
	texts: Callable = Callable()
) -> void:
	_specs[kind] = {"class": script_class, "references": references, "texts": texts}
	if not _entries.has(kind):
		_entries[kind] = {}
		_conflicts[kind] = {}


func kinds() -> Array[StringName]:
	var out: Array[StringName] = []
	for kind: StringName in _specs:
		out.append(kind)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## Registers a Resource under the id it carries. Returns "" on success or the problem.
## A problem is also kept for `validate`. `path` is only used in messages and for the
## file-name check.
func add(kind: StringName, resource: Resource, path: String = "") -> String:
	var problem := _resource_problem(kind, resource, path)
	if not problem.is_empty():
		return _note(problem)
	var id := StringName(resource.get("id"))
	var claims: Dictionary = _conflicts[kind]
	if claims.has(id):
		(claims[id] as Array).append(_label(path))
		return "duplicate id"
	var table: Dictionary = _entries[kind]
	if table.has(id):
		var first: Entry = table[id]
		claims[id] = [_label(first.path), _label(path)]
		table.erase(id)
		return "duplicate id"
	var entry := Entry.new()
	entry.kind = kind
	entry.id = id
	entry.resource = resource
	entry.path = path
	table[id] = entry
	return ""


## Why a Resource cannot be registered as `kind`, as the message to keep, or "".
func _resource_problem(kind: StringName, resource: Resource, path: String) -> String:
	if not _specs.has(kind):
		return "%s: kind is not declared" % _where(kind, &"?", path)
	if resource == null:
		return "%s: resource is missing" % _where(kind, &"?", path)
	var expected: StringName = _specs[kind]["class"]
	var script := resource.get_script() as Script
	if script == null or script.get_global_name() != expected:
		return "%s: expected a %s resource" % [_where(kind, &"?", path), expected]
	var raw: Variant = resource.get("id")
	if not (raw is StringName or raw is String) or not _id_pattern.search(String(raw)):
		return "%s: id '%s' is not lower snake case" % [_where(kind, &"?", path), raw]
	if not path.is_empty() and path.get_file().get_basename() != String(raw):
		return "%s: id does not match the file name" % _where(kind, StringName(raw), path)
	return ""


## Loads every .tres in `dir` (not its subfolders) and adds the Resources of `kind`.
## Files that are not of that kind are reported, not skipped quietly.
func scan_dir(kind: StringName, dir: String) -> void:
	var files := Array(DirAccess.get_files_at(dir))
	if files.size() > MAX_FILES_PER_DIR:
		_note("%s: more than %d files" % [dir, MAX_FILES_PER_DIR])
		return
	files.sort()
	for file: String in files:
		# Exported projects list resources as `name.tres.remap`.
		var clean := file.trim_suffix(".remap")
		if not clean.ends_with(".tres"):
			continue
		var path := dir.path_join(clean)
		var resource := load(path) as Resource
		if resource == null:
			_note("%s: cannot be loaded" % path)
			continue
		add(kind, resource, path)


func has(kind: StringName, id: StringName) -> bool:
	return _entries.has(kind) and (_entries[kind] as Dictionary).has(id)


## The Resource, or null when the id is unknown or in conflict.
func get_resource(kind: StringName, id: StringName) -> Resource:
	if not has(kind, id):
		return null
	return (_entries[kind][id] as Entry).resource


func get_entry(kind: StringName, id: StringName) -> Entry:
	if not has(kind, id):
		return null
	return _entries[kind][id] as Entry


## Registered ids of a kind, sorted.
func ids(kind: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if _entries.has(kind):
		for id: StringName in _entries[kind]:
			out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func count(kind: StringName) -> int:
	return (_entries[kind] as Dictionary).size() if _entries.has(kind) else 0


## Every problem found so far, including dangling references. Sorted, no repeats.
func validate() -> Array[String]:
	var out: Array[String] = _problems.duplicate()
	for kind in kinds():
		var claims: Dictionary = _conflicts[kind]
		for id: StringName in claims:
			var paths: Array = (claims[id] as Array).duplicate()
			paths.sort()
			out.append("%s: id is claimed by %s" % [_where(kind, id, ""), ", ".join(paths)])
		var spec: Dictionary = _specs[kind]
		var extractor: Callable = spec["references"]
		if not extractor.is_valid():
			continue
		for id in ids(kind):
			var entry := get_entry(kind, id)
			for ref: Dictionary in extractor.call(entry.resource):
				var target_kind := StringName(ref.get("kind", ""))
				var target_id := StringName(ref.get("id", ""))
				if not has(target_kind, target_id):
					var source := _where(kind, id, "")
					out.append(
						(
							"%s: %s refers to unknown %s '%s'"
							% [source, ref.get("field", ""), target_kind, target_id]
						)
					)
	var unique: Array[String] = []
	out.sort()
	for line in out:
		if unique.is_empty() or unique[unique.size() - 1] != line:
			unique.append(line)
	return unique


# --- localization -----------------------------------------------------------------


static func loc_key(kind: StringName, id: StringName, field: String) -> String:
	return "%s.%s.%s" % [kind, id, field]


## Every localizable string of every registered Resource: key -> source text.
## Empty texts are left out.
func source_texts() -> Dictionary:
	var out: Dictionary = {}
	for kind in kinds():
		var extractor: Callable = _specs[kind]["texts"]
		if not extractor.is_valid():
			continue
		for id in ids(kind):
			var fields: Dictionary = extractor.call(get_entry(kind, id).resource)
			for field: String in fields:
				var text := String(fields[field])
				if not text.is_empty():
					out[loc_key(kind, id, field)] = text
	return out


## Compares the base-language catalogue with the content (and `extra_texts`, strings the
## game shows that no Resource holds): keys the content needs and
## the catalogue lacks, keys the catalogue keeps for content that is gone, and texts
## that no longer match the Resource they were taken from. Sorted.
func check_locale(locale: HllLocale, extra_texts: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	var source := source_texts()
	source.merge(extra_texts)
	for key: String in source:
		if not locale.has(key):
			out.append("%s: missing from %s" % [key, locale.language])
		elif locale.text(key) != source[key]:
			out.append("%s: text differs from the resource" % key)
	for key in locale.keys():
		if not source.has(key):
			out.append("%s: no resource uses this key" % key)
	out.sort()
	return out


# --- internals --------------------------------------------------------------------


func _note(problem: String) -> String:
	_problems.append(problem)
	return problem


static func _label(path: String) -> String:
	return path if not path.is_empty() else "(no file)"


static func _where(kind: StringName, id: StringName, path: String) -> String:
	if path.is_empty():
		return "%s '%s'" % [kind, id]
	return "%s '%s' (%s)" % [kind, id, path]
