class_name EffectsFixture
extends RefCounted
## Builds effects for the tests: the shipped content, or a small catalogue of states, rules
## and activities written in code so a test can control every number.

const ANA: StringName = &"ana"
const BO: StringName = &"bo"


## Effects over the shipped content with `babies` added.
static func shipped(babies: Array[StringName] = [ANA, BO]) -> HllEffects:
	var effects := HllEffects.new(HllEffectsCatalogue.shared())
	for baby in babies:
		assert(effects.add_actor(baby).is_empty())
	return effects


## Effects over a catalogue built from `registry`, with `babies` added.
static func over(registry: HllRegistry, babies: Array[StringName] = [ANA]) -> HllEffects:
	var effects := HllEffects.new(HllEffectsCatalogue.from_registry(registry))
	for baby in babies:
		assert(effects.add_actor(baby).is_empty())
	return effects


## A registry holding only the effects kinds.
static func empty_registry() -> HllRegistry:
	var registry := HllRegistry.new()
	HllEffectsContent.declare_into(registry)
	return registry


static func names(items: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for item: Variant in items:
		out.append(StringName(item))
	return out


static func ints(items: Array) -> Array[int]:
	var out: Array[int] = []
	for item: Variant in items:
		out.append(int(item))
	return out


## A valid activity. `props` overrides any field.
static func activity(id: StringName, props: Dictionary = {}) -> HllEffectActivity:
	var def := HllEffectActivity.new()
	def.id = id
	def.display_name = String(id).capitalize()
	def.hint = "Do the thing."
	_apply(def, props)
	return def


## A valid state with one skill-less identity. `props` overrides any field.
static func state(id: StringName, props: Dictionary = {}) -> HllEffectState:
	var def := HllEffectState.new()
	def.id = id
	def.display_name = String(id).capitalize()
	def.icon_text = "TST"
	def.effect_text = "Does a thing."
	def.cost_text = "Costs a thing."
	def.counter_text = "Undo it."
	def.flavor = "Flavor."
	def.gain_lines = ["{baby} one.", "{baby} two.", "{baby} three."]
	def.cures = names([&"cure_me"])
	_apply(def, props)
	return def


## A valid rule giving `outcomes` ([[state id, weight], ...]) for `activity`.
static func rule(
	id: StringName, activity_id: StringName, outcomes: Array, props: Dictionary = {}
) -> HllEffectRule:
	var def := HllEffectRule.new()
	def.id = id
	def.display_name = String(id).capitalize()
	def.activity = activity_id
	def.cause_text = "Because of {amount}."
	def.hint = "Try it."
	var states: Array[StringName] = []
	var weights: Array[int] = []
	for outcome: Array in outcomes:
		states.append(StringName(outcome[0]))
		weights.append(int(outcome[1]))
	def.outcome_states = states
	def.outcome_weights = weights
	_apply(def, props)
	return def


static func grammar() -> HllEffectGrammar:
	var def := HllEffectGrammar.new()
	def.id = &"narration"
	for pool_id in HllEffectGrammar.POOLS:
		var entries: Array[String] = []
		for i in HllEffectGrammar.MIN_POOL:
			entries.append("%s %d {baby} {state} {combo}" % [pool_id, i])
		match pool_id:
			HllEffectGrammar.POOL_OPENER:
				def.openers = entries
			HllEffectGrammar.POOL_CLOSER:
				def.closers = entries
			HllEffectGrammar.POOL_COMBO:
				def.combo_lines = entries
			HllEffectGrammar.POOL_CURE:
				def.cure_lines = entries
			_:
				def.fade_lines = entries
	return def


## A registry with the given content, a valid grammar and nothing else.
static func registry_of(
	activities: Array[HllEffectActivity],
	states: Array[HllEffectState],
	rules: Array[HllEffectRule],
	with_grammar: bool = true
) -> HllRegistry:
	var registry := empty_registry()
	for def in activities:
		registry.add(HllEffectsContent.KIND_ACTIVITY, def)
	for def in states:
		registry.add(HllEffectsContent.KIND_STATE, def)
	for def in rules:
		registry.add(HllEffectsContent.KIND_RULE, def)
	if with_grammar:
		registry.add(HllEffectsContent.KIND_GRAMMAR, grammar())
	return registry


## A small content set: activities `a` and `cure_me`, states `s1` and `s2`, one rule
## `r1` (a >= 2 gives s1 or s2).
static func small_registry(
	state_props: Dictionary = {}, rule_props: Dictionary = {}
) -> HllRegistry:
	var activities: Array[HllEffectActivity] = [activity(&"a"), activity(&"cure_me")]
	var states: Array[HllEffectState] = [state(&"s1", state_props), state(&"s2", state_props)]
	var rules: Array[HllEffectRule] = [
		rule(&"r1", &"a", [[&"s1", 1], [&"s2", 1]], merged({"min_amount": 2.0}, rule_props))
	]
	return registry_of(activities, states, rules)


## Counts an activity `times` times.
static func tally(
	effects: HllEffects, actor: StringName, activity_id: StringName, times: int
) -> void:
	var left := times
	while left > 0:
		var step := mini(left, HllEffects.MAX_TIMES)
		var result := effects.record(actor, activity_id, step)
		assert(result.ok(), result.problem)
		left -= step


## The states a baby holds, as a sorted list of ids (combo states included).
static func held_ids(effects: HllEffects, actor: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for item in effects.active(actor):
		out.append(item["id"])
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


static func merged(base: Dictionary, extra: Dictionary) -> Dictionary:
	var out := base.duplicate()
	out.merge(extra, true)
	return out


static func _apply(target: Resource, props: Dictionary) -> void:
	for key: String in props:
		var value: Variant = props[key]
		if value is Array:
			match key:
				"outcome_weights":
					value = ints(value)
				"gain_lines":
					var lines: Array[String] = []
					for line: Variant in value:
						lines.append(String(line))
					value = lines
				_:
					value = names(value)
		target.set(key, value)
