class_name HllEndingRules
extends RefCounted
## The condition language shared by endings and epilogue beats, and the limits every
## ending number stays inside.
##
## A condition is one plain dictionary that names exactly one subject and at least one
## bound:
##   {"axis": <axis id>, "min": int, "max": int}   a reputation axis of the scope
##   {"tag": <tag id>, "min": int, "max": int}     how many tagged actions were done
##   {"fact": <fact id>, "min": int, "max": int}   a campaign fact the caller supplies
## Bounds are inclusive. A missing axis, tag or fact counts as 0, so a condition on
## something that never happened is decided, never an error.

const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const TRIGGER_PATTERN: String = "^[a-z][a-z0-9_]{0,31}(\\.[a-z0-9_]{1,40}){1,3}$"
## Every axis value stays inside [-AXIS_LIMIT, AXIS_LIMIT].
const AXIS_LIMIT: int = 1000
## One action moves one axis by at most this much.
const MAX_DELTA: int = 50
## Tag and fact counts stay inside [0, COUNT_LIMIT].
const COUNT_LIMIT: int = 100000
const MAX_CONDITIONS: int = 6
## Campaign facts an ending or beat may read. The caller fills them from the campaign;
## anything else is refused.
const FACTS: Array[StringName] = [
	&"bosses_defeated",
	&"secrets_found",
	&"days_played",
	&"neighbours_met",
	&"suspicion_peak",
	&"babies",
]
const SUBJECT_KEYS: Array[String] = ["axis", "tag", "fact"]

static var _ids: RegEx = null


## The values a condition is checked against: one reputation view plus the facts.
class Scope:
	extends RefCounted
	## axis id -> int
	var axes: Dictionary = {}
	## tag id -> int
	var tags: Dictionary = {}
	## fact id -> int
	var facts: Dictionary = {}

	func value_of(condition: Dictionary) -> int:
		if condition.has("axis"):
			return int(axes.get(StringName(str(condition["axis"])), 0))
		if condition.has("tag"):
			return int(tags.get(StringName(str(condition["tag"])), 0))
		return int(facts.get(StringName(str(condition.get("fact", ""))), 0))


static func is_id(text: String) -> bool:
	if _ids == null:
		_ids = RegEx.new()
		_ids.compile(ID_PATTERN)
	return _ids.search(text) != null


## True when every condition holds in `scope`. An empty list always holds.
static func all_hold(conditions: Array[Dictionary], scope: Scope) -> bool:
	for condition in conditions:
		if not holds(condition, scope):
			return false
	return true


static func holds(condition: Dictionary, scope: Scope) -> bool:
	var value := scope.value_of(condition)
	if condition.has("min") and value < int(condition["min"]):
		return false
	if condition.has("max") and value > int(condition["max"]):
		return false
	return true


## "" when `condition` is well formed against the known axes and tags, else why not.
static func condition_problem(
	condition: Variant, axes: Array[StringName], tags: Array[StringName]
) -> String:
	if not condition is Dictionary:
		return "a condition must be a dictionary"
	var cond: Dictionary = condition
	var subjects := 0
	for key: String in SUBJECT_KEYS:
		if cond.has(key):
			subjects += 1
	if subjects != 1:
		return "a condition names exactly one of axis, tag or fact"
	for key: Variant in cond:
		if not str(key) in ["axis", "tag", "fact", "min", "max"]:
			return "unknown condition key '%s'" % key
	var subject_problem := _subject_problem(cond, axes, tags)
	if not subject_problem.is_empty():
		return subject_problem
	return _bounds_problem(cond)


static func _subject_problem(
	cond: Dictionary, axes: Array[StringName], tags: Array[StringName]
) -> String:
	if cond.has("axis") and not axes.has(StringName(str(cond["axis"]))):
		return "unknown axis '%s'" % cond["axis"]
	if cond.has("tag") and not tags.has(StringName(str(cond["tag"]))):
		return "no action carries the tag '%s'" % cond["tag"]
	if cond.has("fact") and not FACTS.has(StringName(str(cond["fact"]))):
		return "unknown fact '%s'" % cond["fact"]
	return ""


static func _bounds_problem(cond: Dictionary) -> String:
	if not cond.has("min") and not cond.has("max"):
		return "a condition needs a min or a max"
	var limit := AXIS_LIMIT if cond.has("axis") else COUNT_LIMIT
	var low := -limit if cond.has("axis") else 0
	for key: String in ["min", "max"]:
		if not cond.has(key):
			continue
		if not cond[key] is int:
			return "%s must be a whole number" % key
		if int(cond[key]) < low or int(cond[key]) > limit:
			return "%s is outside %d..%d" % [key, low, limit]
	if cond.has("min") and cond.has("max") and int(cond["min"]) > int(cond["max"]):
		return "min is above max"
	return ""


## A scope where every condition in `conditions` sits exactly on its bound (min when it
## has one, else max) and everything else is 0. Used to prove a rule can be met.
static func witness(conditions: Array[Dictionary]) -> Scope:
	var scope := Scope.new()
	for cond in conditions:
		var value := int(cond["min"]) if cond.has("min") else int(cond["max"])
		var table: Dictionary = scope.facts
		var key := StringName(str(cond.get("fact", "")))
		if cond.has("axis"):
			table = scope.axes
			key = StringName(str(cond["axis"]))
		elif cond.has("tag"):
			table = scope.tags
			key = StringName(str(cond["tag"]))
		if table.has(key):
			value = maxi(int(table[key]), value) if cond.has("min") else int(table[key])
		table[key] = value
	return scope


static func clamp_axis(value: int) -> int:
	return clampi(value, -AXIS_LIMIT, AXIS_LIMIT)


static func clamp_count(value: int) -> int:
	return clampi(value, 0, COUNT_LIMIT)
