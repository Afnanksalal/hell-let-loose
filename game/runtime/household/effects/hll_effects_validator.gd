class_name HllEffectsValidator
extends RefCounted
## Checks the effects content before it ships (D130 to D136), so a rule that can never fire,
## a state with no way out or a skill the battle cannot play is a content error and not a
## surprise at night. `HllContent.check` runs it, so the smoke test does too.

const MAX_STATES: int = 100
const MAX_POOL: int = 40
const MIN_GAIN_LINES: int = 3
const MAX_GAIN_LINES: int = 16
## Verbs a rule's activity may come from: the household's own and the cry.
const SOURCE_VERBS: Array[StringName] = [
	&"take",
	&"drop",
	&"eat",
	&"feed_dog",
	&"feed",
	&"hug",
	&"pet_dog",
	&"nap",
	&"break_vase",
	&"climb",
	&"assist",
	&"hide",
	&"unhide",
	&"distract",
	&"return_home",
	HllEffectActivity.VERB_CRY,
]


## Every problem in the effects content of `registry`, sorted. Empty when it is consistent.
static func validate(registry: HllRegistry) -> Array[String]:
	var catalogue := HllEffectsCatalogue.from_registry(registry)
	var problems: Array[String] = []
	_check_activities(catalogue, problems)
	_check_rules(catalogue, problems)
	_check_states(catalogue, registry, problems)
	_check_grammar(catalogue, problems)
	_check_reachability(catalogue, problems)
	problems.append_array(HllSceneActivities.problems(catalogue))
	problems.sort()
	return problems


static func _check_activities(catalogue: HllEffectsCatalogue, problems: Array[String]) -> void:
	for id in catalogue.activity_ids():
		var def := catalogue.activity(id)
		var where := "effect_activity '%s'" % id
		if def.verb != &"" and not SOURCE_VERBS.has(def.verb):
			problems.append("%s: verb '%s' is not a household verb" % [where, def.verb])
		if def.display_name.is_empty():
			problems.append("%s: has no name" % where)
		if def.hint.is_empty():
			problems.append("%s: has no hint saying how to do it" % where)


static func _check_rules(catalogue: HllEffectsCatalogue, problems: Array[String]) -> void:
	for id in catalogue.rule_ids():
		var rule := catalogue.rule(id)
		var where := "effect_rule '%s'" % id
		var absence := rule.min_amount == 0.0 and rule.max_amount == 0.0
		if rule.min_amount <= 0.0 and not absence:
			problems.append("%s: a threshold of 0 needs a limit of 0 (it means 'did none')" % where)
		if rule.max_amount >= 0.0 and rule.max_amount < rule.min_amount:
			problems.append("%s: the upper limit is below the threshold" % where)
		var def := catalogue.activity(rule.activity)
		if def != null and def.daily_cap < rule.min_amount:
			problems.append("%s: %s can never reach the threshold" % [where, rule.activity])
		_check_outcomes(rule, catalogue, where, problems)
		if rule.cause_text.is_empty() or rule.hint.is_empty():
			problems.append("%s: needs a cause text and a hint" % where)
		if rule.prevented_by.has(rule.activity):
			problems.append("%s: is prevented by its own activity" % where)


static func _check_outcomes(
	rule: HllEffectRule, catalogue: HllEffectsCatalogue, where: String, problems: Array[String]
) -> void:
	if rule.outcome_states.size() != rule.outcome_weights.size():
		problems.append("%s: states and weights do not line up" % where)
		return
	var distinct: Array[StringName] = []
	for i in rule.outcome_states.size():
		var state := catalogue.state(rule.outcome_states[i])
		if rule.outcome_weights[i] < 1:
			problems.append("%s: weight %d is not positive" % [where, rule.outcome_weights[i]])
		if state != null and state.is_combo():
			problems.append("%s: gives the combo state '%s'" % [where, state.id])
		if not distinct.has(rule.outcome_states[i]):
			distinct.append(rule.outcome_states[i])
	if distinct.size() < 2:
		problems.append("%s: needs at least two different outcomes" % where)


static func _check_states(
	catalogue: HllEffectsCatalogue, registry: HllRegistry, problems: Array[String]
) -> void:
	if catalogue.state_ids().size() > MAX_STATES:
		problems.append("effect_state: more than %d states" % MAX_STATES)
	var pairs: Array[String] = []
	for id in catalogue.state_ids():
		var state := catalogue.state(id)
		var where := "effect_state '%s'" % id
		_check_state_text(state, where, problems)
		if state.max_nights < state.duration_nights:
			problems.append("%s: lasts longer than its maximum" % where)
		if not state.is_combo() and state.cures.is_empty() and state.reset_on.is_empty():
			problems.append("%s: has no counterplay (cures or reset_on)" % where)
		_check_skills(state, registry, where, problems)
		if state.is_combo():
			_check_combo(state, catalogue, pairs, where, problems)


static func _check_state_text(
	state: HllEffectState, where: String, problems: Array[String]
) -> void:
	if state.display_name.is_empty() or state.icon_text.is_empty() or state.icon_text.length() > 4:
		problems.append("%s: needs a name and an icon of one to four letters" % where)
	for text in [state.effect_text, state.cost_text, state.counter_text, state.flavor]:
		if (text as String).is_empty():
			problems.append("%s: needs effect, cost, counter and flavor text" % where)
			break
	if state.gain_lines.size() < MIN_GAIN_LINES or state.gain_lines.size() > MAX_GAIN_LINES:
		problems.append("%s: needs %d to %d gain lines" % [where, MIN_GAIN_LINES, MAX_GAIN_LINES])
	for line in state.gain_lines:
		if not line.contains("{baby}"):
			problems.append("%s: a gain line does not name the baby" % where)
			break


static func _check_skills(
	state: HllEffectState, registry: HllRegistry, where: String, problems: Array[String]
) -> void:
	for move_id in state.skills:
		var move := registry.get_resource(HllEffectsContent.KIND_MOVE, move_id) as HllMove
		if move == null:
			continue
		if move.chart.is_empty() or move.length_beats <= 0.0:
			problems.append("%s: skill '%s' has no chart" % [where, move_id])
		for note: Variant in move.chart:
			var valid: bool = (
				note is Dictionary
				and int((note as Dictionary).get("lane", -1)) in range(4)
				and float((note as Dictionary).get("beat", -1.0)) >= 0.0
				and float((note as Dictionary).get("beat", -1.0)) < move.length_beats
			)
			if not valid:
				problems.append("%s: skill '%s' has a note off the chart" % [where, move_id])
				break


static func _check_combo(
	state: HllEffectState,
	catalogue: HllEffectsCatalogue,
	pairs: Array[String],
	where: String,
	problems: Array[String]
) -> void:
	if state.fuses.size() != 2 or state.fuses[0] == state.fuses[1]:
		problems.append("%s: a combo fuses exactly two different states" % where)
		return
	for part in state.fuses:
		var def := catalogue.state(part)
		if def != null and def.is_combo():
			problems.append("%s: fuses the combo state '%s'" % [where, part])
	var ordered: Array[String] = [String(state.fuses[0]), String(state.fuses[1])]
	ordered.sort()
	var pair := "+".join(ordered)
	if pairs.has(pair):
		problems.append("%s: another combo already fuses %s" % [where, pair])
	pairs.append(pair)


static func _check_grammar(catalogue: HllEffectsCatalogue, problems: Array[String]) -> void:
	if catalogue.grammar == null:
		problems.append("effect_grammar: there is no narration grammar")
		return
	for pool_id in HllEffectGrammar.POOLS:
		var size := catalogue.grammar.pool(pool_id).size()
		if size < HllEffectGrammar.MIN_POOL or size > MAX_POOL:
			problems.append(
				(
					"effect_grammar: pool '%s' needs %d to %d entries"
					% [pool_id, HllEffectGrammar.MIN_POOL, MAX_POOL]
				)
			)


## Every base state must be reachable from some rule, and every rule's activity must be
## recorded by something, or the content could never be played.
static func _check_reachability(catalogue: HllEffectsCatalogue, problems: Array[String]) -> void:
	var given: Array[StringName] = []
	for rule_id in catalogue.rule_ids():
		for state_id in catalogue.rule(rule_id).outcome_states:
			given.append(state_id)
	for id in catalogue.state_ids():
		var state := catalogue.state(id)
		if not state.is_combo() and not given.has(id):
			problems.append("effect_state '%s': no rule gives it" % id)
		if state.is_combo():
			for part in state.fuses:
				if catalogue.state(part) != null and not given.has(part):
					problems.append("effect_state '%s': part '%s' can never be held" % [id, part])
