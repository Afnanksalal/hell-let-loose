class_name HllEndingValidator
extends RefCounted
## A static check of the ending content, run by `HllContent.check` and so by the smoke
## test. It proves, before anything ships:
##   - every axis, action, ending and beat is well formed (ids, conditions, bounds, texts,
##     tokens, a trigger owned by one action);
##   - there are at least MIN_ENDINGS endings and exactly one fallback with no
##     requirements, so the judge always has an answer;
##   - every other ending can be earned: at the state where its requirements sit exactly
##     on their bounds, it qualifies and the judge picks it;
##   - every subject has at least MIN_BEATS beats, and for every ending each subject has a
##     beat with no conditions, so an epilogue can always be composed.
## Every problem is one sorted line naming the content.

const MIN_ENDINGS: int = 10
const MIN_BEATS: int = 5
const MAX_TEXT: int = 600
const MAX_MEMORY: int = 80
const MAX_AFFINITY: int = 5
const MAX_DAILY_CAP: int = 20
const MAX_WEIGHT: int = 10
const CORE_SUBJECT: int = -1

var _problems: Array[String] = []
var _catalogue: HllEndingCatalogue
var _axes: Array[StringName] = []
var _tags: Array[StringName] = []


static func validate(registry: HllRegistry) -> Array[String]:
	var validator := HllEndingValidator.new()
	return validator._run(HllEndingCatalogue.from_registry(registry))


static func validate_catalogue(catalogue: HllEndingCatalogue) -> Array[String]:
	return HllEndingValidator.new()._run(catalogue)


func _run(catalogue: HllEndingCatalogue) -> Array[String]:
	_catalogue = catalogue
	_axes = catalogue.axis_ids()
	_tags = catalogue.tag_ids()
	if _axes.is_empty():
		_problems.append("endings: there are no reputation axes")
	for id in _axes:
		_check_axis(catalogue.axes[id] as HllReputationAxis)
	_check_triggers()
	for id in catalogue.action_ids():
		_check_action(catalogue.action(id))
	_check_endings()
	_check_beats()
	_problems.sort()
	return _problems


func _note(where: String, problem: String) -> void:
	_problems.append("%s: %s" % [where, problem])


func _check_axis(axis: HllReputationAxis) -> void:
	var where := "rep_axis '%s'" % axis.id
	for text in [axis.title, axis.low_word, axis.high_word]:
		if String(text).strip_edges().is_empty() or String(text).length() > MAX_MEMORY:
			_note(where, "title and both words need 1..%d characters" % MAX_MEMORY)
			return


func _check_triggers() -> void:
	var owners: Dictionary = {}
	for id in _catalogue.action_ids():
		for trigger in _catalogue.action(id).triggers:
			if owners.has(trigger):
				_note(
					"rep_action '%s'" % id, "trigger '%s' is also %s's" % [trigger, owners[trigger]]
				)
			owners[trigger] = id


func _check_action(action: HllReputationAction) -> void:
	var where := "rep_action '%s'" % action.id
	var pattern := RegEx.new()
	pattern.compile(HllEndingRules.TRIGGER_PATTERN)
	if action.triggers.is_empty():
		_note(where, "needs at least one trigger")
	for trigger in action.triggers:
		if pattern.search(String(trigger)) == null:
			_note(where, "trigger '%s' is not a dotted lower-case name" % trigger)
	if action.deltas.is_empty():
		_note(where, "moves no axis")
	for axis: Variant in action.deltas:
		var delta: Variant = action.deltas[axis]
		if not _axes.has(StringName(str(axis))):
			_note(where, "unknown axis '%s'" % axis)
		if not delta is int or absi(int(delta)) > HllEndingRules.MAX_DELTA or int(delta) == 0:
			_note(where, "the change of '%s' must be a non-zero whole number within 50" % axis)
	for tag in action.tags:
		if not HllEndingRules.is_id(String(tag)):
			_note(where, "tag '%s' is not lower snake case" % tag)
	if action.daily_cap < 1 or action.daily_cap > MAX_DAILY_CAP:
		_note(where, "daily_cap must be 1..%d" % MAX_DAILY_CAP)
	if action.memory.strip_edges().is_empty() or action.memory.length() > MAX_MEMORY:
		_note(where, "memory needs 1..%d characters" % MAX_MEMORY)
	if "{" in action.memory or "}" in action.memory:
		_note(where, "memory may not hold tokens")


func _check_endings() -> void:
	var ids := _catalogue.ending_ids()
	if ids.size() < MIN_ENDINGS:
		_note("endings", "there are %d endings; at least %d" % [ids.size(), MIN_ENDINGS])
	var fallbacks: Array[StringName] = []
	for id in ids:
		var ending := _catalogue.ending(id)
		if ending.fallback:
			fallbacks.append(id)
		_check_ending(ending)
	if fallbacks.size() != 1:
		_note("endings", "there must be exactly one fallback, found %d" % fallbacks.size())
		return
	for id in ids:
		if not _catalogue.ending(id).fallback:
			_check_earnable(_catalogue.ending(id))


func _check_ending(ending: HllEnding) -> void:
	var where := "ending '%s'" % ending.id
	if ending.fallback and not ending.requirements.is_empty():
		_note(where, "the fallback may not have requirements")
	if not ending.fallback and ending.requirements.is_empty():
		_note(where, "needs at least one requirement")
	_check_conditions(where, ending.requirements)
	for axis: Variant in ending.affinity:
		var weight: Variant = ending.affinity[axis]
		if not _axes.has(StringName(str(axis))):
			_note(where, "affinity names unknown axis '%s'" % axis)
		if not weight is int or absi(int(weight)) > MAX_AFFINITY:
			_note(where, "affinity of '%s' must be a whole number within 5" % axis)
	_check_text(where + " title", ending.title, CORE_SUBJECT)
	for i in 3:
		_check_text(where + " core %d" % i, ending.cores()[i], CORE_SUBJECT)


func _check_earnable(ending: HllEnding) -> void:
	var where := "ending '%s'" % ending.id
	for cond in ending.requirements:
		if not HllEndingRules.condition_problem(cond, _axes, _tags).is_empty():
			return
	var scope := HllEndingRules.witness(ending.requirements)
	if not HllEndingRules.all_hold(ending.requirements, scope):
		_note(where, "its requirements cannot all hold together")
		return
	var verdict := HllEndingJudge.judge(_catalogue, scope)
	if verdict.ending != ending.id:
		_note(where, "loses to '%s' at its own threshold" % verdict.ending)


func _check_conditions(where: String, conditions: Array[Dictionary]) -> void:
	if conditions.size() > HllEndingRules.MAX_CONDITIONS:
		_note(where, "at most %d conditions" % HllEndingRules.MAX_CONDITIONS)
	for cond in conditions:
		var problem := HllEndingRules.condition_problem(cond, _axes, _tags)
		if not problem.is_empty():
			_note(where, problem)


func _check_text(where: String, text: String, subject: int) -> void:
	if text.strip_edges().is_empty() or text.length() > MAX_TEXT:
		_note(where, "needs 1..%d characters" % MAX_TEXT)
		return
	var allowed := HllEndingComposer.allowed_tokens(subject)
	for token in HllEndingComposer.tokens_in(text):
		if not allowed.has(token):
			_note(where, "token {%s} is not available here" % token)


func _check_beats() -> void:
	for id: StringName in HllEndingCatalogue.sorted_ids(_catalogue.beats):
		var beat := _catalogue.beats[id] as HllEpilogueBeat
		var where := "epilogue_beat '%s'" % id
		_check_conditions(where, beat.conditions)
		_check_text(where, beat.text, beat.subject)
		if beat.weight < 1 or beat.weight > MAX_WEIGHT:
			_note(where, "weight must be 1..%d" % MAX_WEIGHT)
		for ending in beat.endings:
			if _catalogue.ending(ending) == null:
				_note(where, "unknown ending '%s'" % ending)
	for subject: int in HllEpilogueBeat.Subject.values():
		var name := HllEndingComposer.subject_name(subject)
		var ids := _catalogue.beat_ids(subject)
		if ids.size() < MIN_BEATS:
			_note("epilogue %s" % name, "has %d beats; at least %d" % [ids.size(), MIN_BEATS])
		for ending in _catalogue.ending_ids():
			if not _has_sure_beat(ids, ending):
				_note("epilogue %s" % name, "no unconditional beat for ending '%s'" % ending)


func _has_sure_beat(ids: Array[StringName], ending: StringName) -> bool:
	for id in ids:
		var beat := _catalogue.beats[id] as HllEpilogueBeat
		if beat.conditions.is_empty() and (beat.endings.is_empty() or beat.endings.has(ending)):
			return true
	return false
