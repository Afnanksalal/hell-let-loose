class_name HllNovelty
extends RefCounted
## What this save has already seen, so generators can prefer the unseen.
##
## `score(kind, key)` is 1.0 for something never marked. Each `mark` makes the pair
## less fresh: the score is 1 / (1 + weight), where weight is the number of marks
## decayed by the days since the last one (it halves every HALF_LIFE_DAYS). Time is
## the campaign day set with `set_day`, never a clock, so a replay scores the same.
##
## The history is bounded: at most MAX_KINDS kinds of MAX_KEYS_PER_KIND keys. When a
## kind is full, the stalest entry (the highest score, ties by key) is dropped to
## make room. It is saved in the campaign section `variety` (see HllVariety).

const VERSION: int = 1
## Every generator of the campaign marks its own kinds here (lines, day parts, endings, items,
## bosses, feedback lines; D231). The total size is bounded by MAX_TOTAL_KEYS, not by this.
const MAX_KINDS: int = 64
const MAX_KEYS_PER_KIND: int = 4096
## Keys across every kind (D212). The whole history then fits the campaign save and the
## replicated world domain: at most about 0.5 MB of JSON with the longest keys.
const MAX_TOTAL_KEYS: int = 6144
const MAX_KEY_LENGTH: int = 64
const MAX_COUNT: int = 1000
const MAX_DAY: int = 100000
const HALF_LIFE_DAYS: float = 12.0
const NAME_PATTERN: String = "^[a-z][a-z0-9_]{0,31}$"

var _day: int = 0
## kind -> {key -> {"n": marks, "d": day of the last mark}}
var _seen: Dictionary = {}
var _name_regex: RegEx


func _init() -> void:
	_name_regex = RegEx.new()
	_name_regex.compile(NAME_PATTERN)


## The campaign day that ages the history. Never goes backwards.
func set_day(day: int) -> void:
	_day = clampi(maxi(day, _day), 0, MAX_DAY)


func day() -> int:
	return _day


## 1.0 for the unseen, falling toward 0 the more recently and often it was marked.
## An invalid kind or key counts as unseen.
func score(kind: StringName, key: String) -> float:
	var entry := _entry(kind, key)
	if entry.is_empty():
		return 1.0
	var age := maxi(_day - int(entry["d"]), 0)
	var weight := float(entry["n"]) * pow(0.5, float(age) / HALF_LIFE_DAYS)
	return 1.0 / (1.0 + weight)


## How many times the pair was marked (0 when unseen or evicted).
func seen_count(kind: StringName, key: String) -> int:
	var entry := _entry(kind, key)
	return 0 if entry.is_empty() else int(entry["n"])


## Records that the pair was just used. Returns false for an invalid kind or key,
## which changes nothing.
func mark(kind: StringName, key: String) -> bool:
	if not _valid(kind, key):
		return false
	if not _seen.has(kind):
		if _seen.size() >= MAX_KINDS:
			return false
		_seen[kind] = {}
	var table: Dictionary = _seen[kind]
	if not table.has(key):
		if table.size() >= MAX_KEYS_PER_KIND:
			_evict(table)
		elif total() >= MAX_TOTAL_KEYS:
			_evict(_largest_table())
		table[key] = {"n": 0, "d": _day}
	var entry: Dictionary = table[key]
	entry["n"] = mini(int(entry["n"]) + 1, MAX_COUNT)
	entry["d"] = _day
	return true


## Number of remembered keys of a kind.
func size(kind: StringName) -> int:
	return (_seen[kind] as Dictionary).size() if _seen.has(kind) else 0


## Number of remembered keys of every kind.
func total() -> int:
	var count := 0
	for kind: StringName in _seen:
		count += (_seen[kind] as Dictionary).size()
	return count


func clear() -> void:
	_seen.clear()


# --- saving -----------------------------------------------------------------------


func to_dict() -> Dictionary:
	var seen: Dictionary = {}
	for kind: StringName in _seen:
		var table: Dictionary = {}
		for key: String in _seen[kind]:
			var entry: Dictionary = _seen[kind][key]
			table[key] = [int(entry["n"]), int(entry["d"])]
		seen[String(kind)] = table
	return {"version": VERSION, "day": _day, "seen": seen}


## Reads untrusted data. Anything that is not valid is dropped and the rest is kept, so
## a damaged history never stops a load. Limits are enforced as it reads.
static func from_dict(data: Variant) -> HllNovelty:
	var out := HllNovelty.new()
	if not data is Dictionary:
		return out
	var raw: Dictionary = data
	if not _is_number(raw.get("version")) or int(raw["version"]) != VERSION:
		return out
	if _is_number(raw.get("day")):
		out._day = clampi(int(raw["day"]), 0, MAX_DAY)
	var seen: Variant = raw.get("seen")
	if not seen is Dictionary:
		return out
	var kinds: Array = (seen as Dictionary).keys()
	kinds.sort()
	for kind: Variant in kinds:
		var table: Variant = (seen as Dictionary)[kind]
		if not (kind is String) or not table is Dictionary:
			continue
		if not out._name_regex.search(kind) or out._seen.size() >= MAX_KINDS:
			continue
		out._read_table(StringName(kind), table)
	return out


## The first problem of untrusted section data, or "".
static func problem(data: Variant) -> String:
	var found := HllSchema.validate(data, schema())
	if not found.is_empty():
		return found
	var count := 0
	for kind: Variant in (data as Dictionary)["seen"]:
		count += ((data as Dictionary)["seen"][kind] as Dictionary).size()
	if count > MAX_TOTAL_KEYS:
		return "$.seen: more than %d keys" % MAX_TOTAL_KEYS
	return ""


static func schema() -> Dictionary:
	var entry := {
		"type": "array", "min": 2, "max": 2, "items": {"type": "int", "min": 0, "max": MAX_DAY}
	}
	return {
		"type": "dict",
		"required": ["version", "day", "seen"],
		"strict": true,
		"fields":
		{
			"version": {"type": "int", "min": VERSION, "max": VERSION},
			"day": {"type": "int", "min": 0, "max": MAX_DAY},
			"seen":
			{
				"type": "dict",
				"max": MAX_KINDS,
				"key_max": 32,
				"values":
				{
					"type": "dict",
					"max": MAX_KEYS_PER_KIND,
					"key_max": MAX_KEY_LENGTH,
					"values": entry
				},
			},
		},
	}


static func default_section() -> Dictionary:
	return HllNovelty.new().to_dict()


# --- internals --------------------------------------------------------------------


func _read_table(kind: StringName, table: Dictionary) -> void:
	var keys: Array = table.keys()
	keys.sort()
	var kept: Dictionary = {}
	var room := MAX_TOTAL_KEYS - total()
	for key: Variant in keys:
		if kept.size() >= MAX_KEYS_PER_KIND or kept.size() >= room:
			break
		var pair: Variant = table[key]
		if not (key is String) or not _valid(kind, key) or not pair is Array:
			continue
		var list: Array = pair
		if list.size() != 2 or not _is_number(list[0]) or not _is_number(list[1]):
			continue
		var count := int(list[0])
		if count < 1 or count > MAX_COUNT:
			continue
		kept[key] = {"n": count, "d": clampi(int(list[1]), 0, MAX_DAY)}
	if not kept.is_empty():
		_seen[kind] = kept


func _entry(kind: StringName, key: String) -> Dictionary:
	if not _seen.has(kind):
		return {}
	var table: Dictionary = _seen[kind]
	return table.get(key, {})


func _valid(kind: StringName, key: String) -> bool:
	return (
		not key.is_empty()
		and key.length() <= MAX_KEY_LENGTH
		and _name_regex.search(String(kind)) != null
	)


func _evict(table: Dictionary) -> void:
	var worst_key := ""
	var worst_score := -1.0
	var keys: Array = table.keys()
	keys.sort()
	for key: String in keys:
		var entry: Dictionary = table[key]
		var age := maxi(_day - int(entry["d"]), 0)
		var weight := float(entry["n"]) * pow(0.5, float(age) / HALF_LIFE_DAYS)
		var value := 1.0 / (1.0 + weight)
		if value > worst_score:
			worst_score = value
			worst_key = key
	table.erase(worst_key)


## The table with the most keys, the first kind by name among equals.
func _largest_table() -> Dictionary:
	var names: Array = _seen.keys()
	names.sort()
	var best: Dictionary = {}
	for kind: StringName in names:
		var table: Dictionary = _seen[kind]
		if table.size() > best.size():
			best = table
	return best


static func _is_number(value: Variant) -> bool:
	return (value is int) or (value is float and is_finite(value))
