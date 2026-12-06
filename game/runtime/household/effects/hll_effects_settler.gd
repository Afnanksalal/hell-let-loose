class_name HllEffectsSettler
extends RefCounted
## Turns one baby's day into what the night gives (D130, D133): which rules fire, which of
## their outcomes is picked and at what level. Pure and seeded: the same tally, history and
## generator state always give the same plan.
##
## Variety: a rule's outcome is a weighted pick. The state the rule gave this baby last time
## is left out, and the one before it counts half, so the same day twice gives a different
## night. Every matching rule draws the same numbers whether or not it fires, so adding a
## rule never shifts what another one rolls.

## Most states one night can give a baby; the rest wait their turn on a later night.
const MAX_GAINS: int = 4
const OLDER_PICK_WEIGHT: float = 0.5


## One rule that fired.
class Plan:
	extends RefCounted
	var rule: HllEffectRule
	var state_id: StringName = &""
	var level: int = 1
	var amount: float = 0.0


## The rules that fire for `actor`, best first, at most `MAX_GAINS`. `events` receives the
## prevented, missed and crowded rules.
static func plan(
	catalogue: HllEffectsCatalogue,
	actor: StringName,
	held: HllEffectsData.Held,
	rng: HllBattleRng,
	events: Array[Dictionary]
) -> Array[Plan]:
	var fired: Array[Plan] = []
	for rule_id in catalogue.rule_ids():
		var rule := catalogue.rule(rule_id)
		var amount: float = held.tally.get(rule.activity, 0.0)
		if not rule.matches(amount):
			continue
		var fire_roll := rng.next_float()
		var pick_roll := rng.next_float()
		var surprise_roll := rng.next_float()
		var blocker := _blocker(rule, held)
		if blocker != &"":
			events.append(
				{"type": &"effect_prevented", "actor": actor, "rule": rule.id, "by": blocker}
			)
		elif fire_roll >= rule.chance:
			events.append({"type": &"effect_missed", "actor": actor, "rule": rule.id})
		else:
			var item := Plan.new()
			item.rule = rule
			item.amount = amount
			item.state_id = pick_outcome(rule, held.picks.get(rule.id, []), pick_roll)
			item.level = rule.level_for(amount, surprise_roll < rule.surprise)
			fired.append(item)
	fired.sort_custom(_first)
	for crowded in fired.slice(MAX_GAINS):
		events.append({"type": &"effect_crowded", "actor": actor, "rule": crowded.rule.id})
	return fired.slice(0, MAX_GAINS)


## The state a rule gives for a roll in [0, 1): a weighted pick that leaves out the state the
## rule gave last time (`history[0]`) and halves the one before (`history[1]`).
static func pick_outcome(rule: HllEffectRule, history: Array, roll: float) -> StringName:
	var weights: Array[float] = []
	var total := 0.0
	for i in rule.outcome_states.size():
		var state_id := rule.outcome_states[i]
		var weight := float(rule.outcome_weights[i])
		if not history.is_empty() and history[0] == state_id and _distinct(rule) > 1:
			weight = 0.0
		elif history.size() > 1 and history[1] == state_id:
			weight *= OLDER_PICK_WEIGHT
		weights.append(weight)
		total += weight
	var target := roll * total
	var running := 0.0
	for i in weights.size():
		running += weights[i]
		if weights[i] > 0.0 and target < running:
			return rule.outcome_states[i]
	for i in range(weights.size() - 1, -1, -1):
		if weights[i] > 0.0:
			return rule.outcome_states[i]
	return rule.outcome_states[0]


## The new history after a rule gave `state_id`.
static func remember(history: Array, state_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = [state_id]
	if not history.is_empty():
		out.append(history[0])
	return out


static func _distinct(rule: HllEffectRule) -> int:
	var seen: Array[StringName] = []
	for state_id in rule.outcome_states:
		if not seen.has(state_id):
			seen.append(state_id)
	return seen.size()


static func _blocker(rule: HllEffectRule, held: HllEffectsData.Held) -> StringName:
	for activity_id in rule.prevented_by:
		if held.tally.get(activity_id, 0.0) > 0.0:
			return activity_id
	return &""


static func _first(a: Plan, b: Plan) -> bool:
	if a.rule.priority != b.rule.priority:
		return a.rule.priority > b.rule.priority
	if not is_equal_approx(a.amount, b.amount):
		return a.amount > b.amount
	return String(a.rule.id) < String(b.rule.id)
