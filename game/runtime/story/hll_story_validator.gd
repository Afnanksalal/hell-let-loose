class_name HllStoryValidator
extends RefCounted
## A static check of every authored story Resource, run by `HllContent.check` and so by
## the smoke test. It reads the content only; no campaign is needed.
##
## What it proves, in three layers:
##   1. Each storylet, clue, objective and narration line is well formed: declared
##      qualities, right value types, prerequisites that can be met together, choices
##      that never write two contradictory values or two rival flags, ids that exist.
##   2. Each participant has a way out: a storylet that needs someone names a fallback
##      that does not, and each phase has a storylet that is always eligible.
##   3. The day cycle is explored over every flag and enum state the story can reach (see
##      HllStoryExplorer). It finds a branch that leaves rival flags true together, a phase
##      with nothing sure to play, and an episode that can start and not finish.
##
## Every problem is one sorted line that names the content and the choice. An empty
## list means the content keeps the contract in HllStoryContract.

const MAX_CHOICES: int = 6

var _problems: Array[String] = []
var _registry: HllRegistry
var _storylets: Dictionary = {}
var _flags: Array[StringName] = []


static func validate(registry: HllRegistry, explore: bool = true) -> Array[String]:
	var validator := HllStoryValidator.new()
	return validator._run(registry, explore)


func _run(registry: HllRegistry, explore: bool) -> Array[String]:
	_registry = registry
	for id in registry.ids(HllContent.KIND_STORYLET):
		_storylets[id] = registry.get_resource(HllContent.KIND_STORYLET, id)
	_flags = HllStoryContract.FLAGS.duplicate()
	for id in registry.ids(HllContent.KIND_CLUE):
		var clue := registry.get_resource(HllContent.KIND_CLUE, id) as HllClue
		if clue.scope == HllClue.Scope.SHARED:
			_flags.append(HllStoryJournal.clue_flag(id))
	for id in _storylets:
		_check_storylet(_storylets[id] as HllStorylet)
	_check_fallback_chains()
	_check_follow_up_cycles()
	_check_arcs()
	_check_journal_content()
	_check_narration()
	if explore and _problems.is_empty():
		_problems.append_array(HllStoryExplorer.explore(_registry, _storylets, _flags))
	var unique: Array[String] = []
	_problems.sort()
	for line in _problems:
		if unique.is_empty() or unique[unique.size() - 1] != line:
			unique.append(line)
	return unique


## The teen arcs (HllStoryContract.ARCS): the flag and the beat are declared, every beat a choice
## can write is read by a later storylet and every beat a storylet reads can be written (so no
## path stops halfway), a storylet that writes the flag or a beat is a teen's only, and the
## flag is written by one.
func _check_arcs() -> void:
	for arc: Dictionary in HllStoryContract.ARCS:
		var flag: StringName = arc["flag"]
		var beat: StringName = arc["beat"]
		var where := "arc '%s'" % flag
		if not HllStoryContract.is_flag(flag) or not HllStoryContract.is_enum(beat):
			_add("%s: the flag or the beat is not declared in the contract" % where)
			continue
		var written: Dictionary = {}
		var read: Dictionary = {}
		var sets_flag := false
		var sets_milestone := false
		var told := false
		for id in _storylets:
			var s := _storylets[id] as HllStorylet
			var writes_arc := false
			for cond: Dictionary in s.conditions:
				told = told or StringName(cond.get("quality", "")) in [flag, beat]
				if (
					StringName(cond.get("quality", "")) == beat
					and String(cond.get("op", "")) == "=="
				):
					read[StringName(str(cond.get("value", "")))] = true
			for choice: Dictionary in s.choices:
				for effect: Dictionary in choice.get("effects", []):
					var quality := StringName(effect.get("quality", ""))
					if quality == beat:
						written[StringName(str(effect.get("value", "")))] = true
						writes_arc = true
					elif quality == flag:
						sets_flag = true
						writes_arc = true
					elif quality == StringName(arc["milestone"]):
						sets_milestone = true
			if writes_arc and not _only_for_teens(s):
				_add("%s: storylet '%s' is not limited to teens" % [where, s.id])
		if not told and not sets_flag and written.is_empty():
			continue  # this story has no such arc
		for value: StringName in HllStoryContract.ENUMS[beat]:
			if not read.has(value):
				_add("%s: no storylet reads the beat '%s'" % [where, value])
			if not written.has(value):
				_add("%s: no choice writes the beat '%s'" % [where, value])
		if not sets_flag:
			_add("%s: no storylet sets %s" % [where, flag])
		elif not sets_milestone:
			_add("%s: no storylet sets its milestone %s" % [where, arc["milestone"]])


## True when the storylet needs the party's youngest stage to be the teen's.
func _only_for_teens(s: HllStorylet) -> bool:
	for cond: Dictionary in s.conditions:
		if (
			StringName(cond.get("quality", "")) == &"scene_stage"
			and String(cond.get("op", "")) == "=="
			and int(cond.get("value", -1)) == HllStoryContract.TEEN_STAGE
		):
			return true
	return false


func _add(problem: String) -> void:
	_problems.append(problem)


# --- storylets --------------------------------------------------------------------


func _check_storylet(s: HllStorylet) -> void:
	var where := "storylet '%s'" % s.id
	if s.phase == Phase.Id.RESULT:
		_add("%s: the result phase cannot carry a storylet" % where)
	if not is_finite(s.weight) or s.weight < 0.0:
		_add("%s: weight must be zero or more" % where)
	if s.text.strip_edges().is_empty():
		_add("%s: text is empty" % where)
	if s.choices.is_empty() or s.choices.size() > MAX_CHOICES:
		_add("%s: needs between 1 and %d choices" % [where, MAX_CHOICES])
	_check_conditions(s.conditions, where)
	_explain_unsatisfiable(s.conditions, where)
	_check_participants(s, where)
	var always_visible := false
	for i in s.choices.size():
		var choice: Dictionary = s.choices[i]
		var here := "%s choice %d" % [where, i]
		for key: Variant in choice:
			if not ["label", "effects", "follow_up", "conditions", "journal"].has(String(key)):
				_add("%s: unknown field '%s'" % [here, key])
		if String(choice.get("label", "")).strip_edges().is_empty():
			_add("%s: label is empty" % here)
		var cconds: Array = choice.get("conditions", [])
		_check_conditions(cconds, here)
		var combined: Array = s.conditions.duplicate()
		combined.append_array(cconds)
		_explain_unsatisfiable(combined, here)
		if cconds.is_empty():
			always_visible = true
		_check_effects(choice.get("effects", []), here)
		_check_journal_entries(choice.get("journal", []), here)
		_check_follow_up(s, choice, here, combined)
	if not s.choices.is_empty() and not always_visible:
		_add("%s: every choice is hidden by conditions, so a player could be stuck" % where)


func _check_participants(s: HllStorylet, where: String) -> void:
	for who in s.participants:
		if not HllStoryContract.PARTICIPANTS.has(who):
			_add("%s: participant '%s' is not declared" % [where, who])
	if s.participants.is_empty():
		if s.fallback_id != &"":
			_add("%s: has a fallback but no participants" % where)
		return
	if s.fallback_id == &"":
		_add(
			"%s: needs a fallback for when %s is away" % [where, ", ".join(_names(s.participants))]
		)
		return
	var fallback := _storylets.get(s.fallback_id) as HllStorylet
	if fallback == null:
		return
	if fallback.phase != s.phase:
		_add("%s: fallback '%s' is in another phase" % [where, s.fallback_id])
	if fallback.fallback_id == s.id:
		_add("%s: fallback '%s' points back at it" % [where, s.fallback_id])


func _check_fallback_chains() -> void:
	for id in _storylets:
		var s := _storylets[id] as HllStorylet
		if s.participants.is_empty():
			continue
		var seen: Dictionary = {s.id: true}
		var cursor: HllStorylet = s
		var reaches_free := false
		for _step in 8:
			cursor = _storylets.get(cursor.fallback_id) as HllStorylet
			if cursor == null:
				break
			if cursor.participants.is_empty():
				reaches_free = true
				break
			if seen.has(cursor.id):
				break
			seen[cursor.id] = true
		if not reaches_free:
			_add("storylet '%s': its fallbacks never reach a storylet that needs nobody" % s.id)


func _check_follow_up(
	s: HllStorylet, choice: Dictionary, where: String, known_conditions: Array
) -> void:
	var follow_id := StringName(choice.get("follow_up", ""))
	if follow_id == &"":
		return
	var follow := _storylets.get(follow_id) as HllStorylet
	if follow == null:
		return
	if follow.phase != s.phase:
		_add("%s: follow-up '%s' is in another phase" % [where, follow_id])
	var facts := _facts_after(known_conditions, choice.get("effects", []))
	for cond: Dictionary in follow.conditions:
		if _fact_refutes(facts, cond):
			_add(
				(
					"%s: follow-up '%s' needs '%s' %s, which this choice rules out"
					% [where, follow_id, cond.get("quality", ""), cond.get("op", "")]
				)
			)
			break


func _check_follow_up_cycles() -> void:
	for id in _storylets:
		var s := _storylets[id] as HllStorylet
		var frontier: Array[StringName] = [s.id]
		var seen: Dictionary = {}
		var loops := false
		while not frontier.is_empty() and not loops:
			var current := _storylets.get(frontier.pop_back()) as HllStorylet
			if current == null or seen.has(current.id):
				continue
			seen[current.id] = true
			for choice: Dictionary in current.choices:
				var next := StringName(choice.get("follow_up", ""))
				if next == s.id:
					loops = true
				elif next != &"":
					frontier.append(next)
		if loops:
			_add("storylet '%s': follow-ups lead back to it, so the story never ends" % s.id)


# --- conditions and effects -------------------------------------------------------


func _check_conditions(conditions: Array, where: String) -> void:
	for cond: Variant in conditions:
		if not cond is Dictionary:
			_add("%s: a condition is not an object" % where)
			continue
		var quality := StringName((cond as Dictionary).get("quality", ""))
		var op := String((cond as Dictionary).get("op", ""))
		var value: Variant = (cond as Dictionary).get("value", 0)
		if not HllStorylet.CONDITION_OPS.has(op):
			_add("%s: condition op '%s' is unknown" % [where, op])
			continue
		if not _is_known_quality(quality):
			_add("%s: condition reads undeclared quality '%s'" % [where, quality])
			continue
		_check_condition_value(quality, op, value, where)


func _check_condition_value(quality: StringName, op: String, value: Variant, where: String) -> void:
	if op == "flag" or op == "not_flag":
		if not _flags.has(quality):
			_add("%s: '%s' is not a flag" % [where, quality])
		return
	if op == ">=" or op == "<=":
		if not (HllStoryContract.is_counter(quality) or quality == HllStorylet.DAY_QUALITY):
			_add("%s: '%s' is not a number" % [where, quality])
		elif not (value is int or value is float):
			_add("%s: '%s' compares with a non-number" % [where, quality])
		return
	if HllStoryContract.is_enum(quality):
		if not (HllStoryContract.ENUMS[quality] as Array).has(StringName(str(value))):
			_add("%s: '%s' can never be '%s'" % [where, quality, value])
	elif _flags.has(quality):
		if not value is bool:
			_add("%s: flag '%s' compares with a non-boolean" % [where, quality])
	elif not (value is int or value is float):
		_add("%s: '%s' compares with a non-number" % [where, quality])


func _is_known_quality(quality: StringName) -> bool:
	return _flags.has(quality) or HllStoryContract.is_declared(quality)


func _check_effects(effects: Variant, where: String) -> void:
	if not effects is Array:
		_add("%s: effects must be a list" % where)
		return
	var writes: Dictionary = {}
	for effect: Variant in effects:
		if not effect is Dictionary:
			_add("%s: an effect is not an object" % where)
			continue
		var op := String((effect as Dictionary).get("op", ""))
		var quality := StringName((effect as Dictionary).get("quality", ""))
		var value: Variant = (effect as Dictionary).get("value", 0)
		if HllStorylet.STATE_OPS.has(op):
			_check_state_effect(op, quality, value, where, writes)
		else:
			_add("%s: effect op '%s' is unknown" % [where, op])
	_check_rivals(writes, where)


func _check_state_effect(
	op: String, quality: StringName, value: Variant, where: String, writes: Dictionary
) -> void:
	if not _is_known_quality(quality) or quality == HllStorylet.DAY_QUALITY:
		_add("%s: effect writes undeclared quality '%s'" % [where, quality])
		return
	if HllStoryContract.is_counter(quality):
		if not (value is int or value is float):
			_add("%s: '%s' is changed by a non-number" % [where, quality])
			return
		var bounds: Array = HllStoryContract.COUNTERS[quality]
		var span := float(bounds[1]) - float(bounds[0])
		if op == "add" and absf(float(value)) > span:
			_add("%s: '%s' changes by more than its whole range" % [where, quality])
		if op == "set" and (float(value) < float(bounds[0]) or float(value) > float(bounds[1])):
			_add("%s: '%s' is set outside %s..%s" % [where, quality, bounds[0], bounds[1]])
		return
	if op == "add":
		_add("%s: 'add' needs a counter, '%s' is not one" % [where, quality])
		return
	if HllStoryContract.is_enum(quality):
		if not (HllStoryContract.ENUMS[quality] as Array).has(StringName(str(value))):
			_add("%s: '%s' cannot be '%s'" % [where, quality, value])
			return
	elif not value is bool:
		_add("%s: flag '%s' is set to a non-boolean" % [where, quality])
		return
	if _truthy(value) and HllStoryContract.GAME_RESULTS.has(quality):
		_add("%s: only the game may set '%s'" % [where, quality])
	if writes.has(quality) and not _same(writes[quality], value):
		_add("%s: sets '%s' to both %s and %s" % [where, quality, writes[quality], value])
	writes[quality] = value


func _check_journal_entries(entries: Variant, where: String) -> void:
	if not entries is Array:
		_add("%s: journal must be a list" % where)
		return
	var seen_ops: Dictionary = {}
	for entry: Variant in entries:
		if not entry is Dictionary:
			_add("%s: a journal entry is not an object" % where)
			continue
		var op := String((entry as Dictionary).get("op", ""))
		var id := StringName(str((entry as Dictionary).get("id", "")))
		if not HllStorylet.JOURNAL_OPS.has(op):
			_add("%s: journal op '%s' is unknown" % [where, op])
		elif op == "discover":
			if not _registry.has(HllContent.KIND_CLUE, id):
				_add("%s: discovers unknown clue '%s'" % [where, id])
		elif not _registry.has(HllContent.KIND_OBJECTIVE, id):
			_add("%s: %ss unknown objective '%s'" % [where, op, id])
		else:
			var seen: Array = seen_ops.get(id, [])
			if (op == "complete" and seen.has("fail")) or (op == "fail" and seen.has("complete")):
				_add("%s: both completes and fails objective '%s'" % [where, id])
			if op == "open" and (seen.has("complete") or seen.has("fail")):
				_add("%s: opens objective '%s' after closing it" % [where, id])
			seen.append(op)
			seen_ops[id] = seen


func _check_rivals(writes: Dictionary, where: String) -> void:
	for group: Array in HllStoryContract.EXCLUSIVE:
		var held: Array[String] = []
		for flag: StringName in group:
			if _truthy(writes.get(flag, false)):
				held.append(String(flag))
		if held.size() > 1:
			_add("%s: sets %s true together" % [where, " and ".join(held)])


# --- satisfiability ---------------------------------------------------------------


## Adds a problem when no state could meet all of `conditions` at once.
func _explain_unsatisfiable(conditions: Array, where: String) -> void:
	var low: Dictionary = {}
	var high: Dictionary = {}
	var equal: Dictionary = {}
	var must: Dictionary = {}
	for cond: Variant in conditions:
		if not cond is Dictionary:
			continue
		var quality := StringName((cond as Dictionary).get("quality", ""))
		var value: Variant = (cond as Dictionary).get("value", 0)
		match String((cond as Dictionary).get("op", "")):
			"flag":
				if not _truthy(must.get(quality, true)):
					_add("%s: needs and forbids '%s'" % [where, quality])
				must[quality] = true
			"not_flag":
				if _truthy(must.get(quality, false)):
					_add("%s: needs and forbids '%s'" % [where, quality])
				must[quality] = false
			">=":
				low[quality] = maxf(float(low.get(quality, -INF)), float(value))
			"<=":
				high[quality] = minf(float(high.get(quality, INF)), float(value))
			"==":
				if equal.has(quality) and not _same(equal[quality], value):
					_add("%s: needs '%s' to equal two values" % [where, quality])
				equal[quality] = value
	var rivals_true: Array[StringName] = []
	for quality: StringName in must:
		if _truthy(must[quality]):
			rivals_true.append(quality)
	for group: Array in HllStoryContract.EXCLUSIVE:
		var needed := 0
		for flag: StringName in group:
			if rivals_true.has(flag):
				needed += 1
		if needed > 1:
			_add("%s: needs rival flags %s together" % [where, ", ".join(_names(group))])
	for quality: StringName in low:
		if high.has(quality) and float(low[quality]) > float(high[quality]):
			_add(
				(
					"%s: '%s' must be at least %s and at most %s"
					% [
						where,
						quality,
						HllStorylet.format_value(low[quality]),
						HllStorylet.format_value(high[quality])
					]
				)
			)
		if HllStoryContract.is_counter(quality):
			var bounds: Array = HllStoryContract.COUNTERS[quality]
			if float(low[quality]) > float(bounds[1]):
				_add(
					(
						"%s: '%s' can never reach %s"
						% [where, quality, HllStorylet.format_value(low[quality])]
					)
				)
	for quality: StringName in high:
		if HllStoryContract.is_counter(quality):
			var bounds: Array = HllStoryContract.COUNTERS[quality]
			if float(high[quality]) < float(bounds[0]):
				_add(
					(
						"%s: '%s' can never be as low as %s"
						% [where, quality, HllStorylet.format_value(high[quality])]
					)
				)
	for quality: StringName in equal:
		var value: Variant = equal[quality]
		if (
			(value is int or value is float)
			and (
				float(value) < float(low.get(quality, -INF))
				or float(value) > float(high.get(quality, INF))
			)
		):
			_add("%s: '%s' equals %s outside its own limits" % [where, quality, value])
		if value is bool and must.has(quality) and not _same(must[quality], value):
			_add("%s: '%s' equals %s but the flag says otherwise" % [where, quality, value])


## What is certainly true after a choice: flags and enums known from the prerequisites,
## overwritten by the choice's own writes.
func _facts_after(conditions: Array, effects: Array) -> Dictionary:
	var facts: Dictionary = {}
	for cond: Variant in conditions:
		if not cond is Dictionary:
			continue
		var quality := StringName((cond as Dictionary).get("quality", ""))
		match String((cond as Dictionary).get("op", "")):
			"flag":
				facts[quality] = true
			"not_flag":
				facts[quality] = false
			"==":
				if _flags.has(quality) or HllStoryContract.is_enum(quality):
					facts[quality] = (cond as Dictionary).get("value")
	for effect: Variant in effects:
		if effect is Dictionary and String((effect as Dictionary).get("op", "")) == "set":
			var quality := StringName((effect as Dictionary).get("quality", ""))
			if _flags.has(quality) or HllStoryContract.is_enum(quality):
				facts[quality] = (effect as Dictionary).get("value")
	return facts


static func _fact_refutes(facts: Dictionary, cond: Dictionary) -> bool:
	var quality := StringName(cond.get("quality", ""))
	if not facts.has(quality):
		return false
	var known: Variant = facts[quality]
	match String(cond.get("op", "")):
		"flag":
			return not _truthy(known)
		"not_flag":
			return _truthy(known)
		"==":
			return str(known) != str(cond.get("value"))
	return false


static func _names(list: Array) -> Array[String]:
	var out: Array[String] = []
	for item: Variant in list:
		out.append(String(item))
	return out


# --- clues, objectives and narration ----------------------------------------------


func _check_journal_content() -> void:
	var discovered: Dictionary = {}
	var opened: Dictionary = {}
	var closed: Dictionary = {}
	for id in _storylets:
		for choice: Dictionary in (_storylets[id] as HllStorylet).choices:
			for entry: Variant in choice.get("journal", []):
				if not entry is Dictionary:
					continue
				var target := StringName(str((entry as Dictionary).get("id", "")))
				match String((entry as Dictionary).get("op", "")):
					"discover":
						discovered[target] = true
					"open":
						opened[target] = true
					"complete", "fail":
						closed[target] = true
	for id in _registry.ids(HllContent.KIND_CLUE):
		var clue := _registry.get_resource(HllContent.KIND_CLUE, id) as HllClue
		if clue.title.strip_edges().is_empty() or clue.text.strip_edges().is_empty():
			_add("clue '%s': title and text are needed" % id)
		if not discovered.has(id):
			_add("clue '%s': no choice discovers it" % id)
	for id in _registry.ids(HllContent.KIND_OBJECTIVE):
		var objective := _registry.get_resource(HllContent.KIND_OBJECTIVE, id) as HllObjective
		if objective.title.strip_edges().is_empty() or objective.text.strip_edges().is_empty():
			_add("objective '%s': title and text are needed" % id)
		if not opened.has(id):
			_add("objective '%s': no choice opens it" % id)
		if not closed.has(id):
			_add("objective '%s': nothing completes or fails it, so it would stay open" % id)
		var pool := 0
		for clue_id in _registry.ids(HllContent.KIND_CLUE):
			if (_registry.get_resource(HllContent.KIND_CLUE, clue_id) as HllClue).objective == id:
				pool += 1
		if objective.clues_needed < 0 or objective.clues_needed > pool:
			_add(
				(
					"objective '%s': needs %d clues but only %d point at it"
					% [id, objective.clues_needed, pool]
				)
			)


func _check_narration() -> void:
	for id in _registry.ids(HllContent.KIND_NARRATION):
		var line := _registry.get_resource(HllContent.KIND_NARRATION, id) as HllNarrationLine
		var where := "narration '%s'" % id
		if line.text.strip_edges().is_empty():
			_add("%s: text is empty" % where)
		if line.phase == Phase.Id.RESULT:
			_add("%s: the result phase has no narration" % where)
		_check_conditions(line.conditions, where)
		_explain_unsatisfiable(line.conditions, where)
		if not line.after_choice.is_empty():
			var target := (
				_storylets.get(StringName(line.after_choice.get("storylet", ""))) as HllStorylet
			)
			var index: Variant = line.after_choice.get("index")
			if target != null:
				if not index is int or index < 0 or index >= target.choices.size():
					_add("%s: after_choice names a choice that does not exist" % where)
		elif line.text.contains("{choice}"):
			_add("%s: {choice} needs an after_choice" % where)


static func _truthy(value: Variant) -> bool:
	return value is bool and value


## Equal values of the same kind. Text compares as text and numbers as numbers; values
## of different kinds are never equal (and never raise).
static func _same(a: Variant, b: Variant) -> bool:
	return HllStorylet.same_value(a, b)
