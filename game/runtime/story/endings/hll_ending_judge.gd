class_name HllEndingJudge
extends RefCounted
## Decides which ending a campaign earned. The rules, in order:
##   1. An ending qualifies when every one of its requirements holds against the party's
##      reputation, tags and the campaign facts.
##   2. Among the endings that qualify (the fallback never counts here), the highest
##      score wins. Score = sum of affinity weight times the party's axis value, plus
##      REQUIREMENT_BONUS for each requirement, so a harder-to-earn ending beats a
##      broader one at the same numbers.
##   3. Equal scores go to the higher priority, then to the lower id. No roll is used,
##      so the same state always earns the same ending.
##   4. When nothing qualifies the fallback ending wins. A valid catalogue has exactly
##      one fallback with no requirements, so every state has an ending.

const REQUIREMENT_BONUS: int = 50
const MAX_FACT: int = HllEndingRules.COUNT_LIMIT


## The judge's answer.
class Verdict:
	extends RefCounted
	var ending: StringName = &""
	var score: int = 0
	## Every ending that qualified, best first: {"id", "score", "priority"}.
	var qualifying: Array[Dictionary] = []
	## "" when the verdict is valid, else why there is no ending.
	var problem: String = ""

	func ok() -> bool:
		return problem.is_empty() and ending != &""


## "" when `facts` is a dictionary of known fact ids to whole numbers in range.
static func facts_problem(facts: Variant) -> String:
	if not facts is Dictionary:
		return "facts must be a dictionary"
	for key: Variant in facts:
		if not HllEndingRules.FACTS.has(StringName(str(key))):
			return "unknown fact '%s'" % key
		var value: Variant = facts[key]
		if not value is int or int(value) < 0 or int(value) > MAX_FACT:
			return "fact '%s' must be a whole number in 0..%d" % [key, MAX_FACT]
	return ""


## `facts` with StringName keys, the form every scope uses. Check it with
## `facts_problem` first.
static func normalized_facts(facts: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in facts:
		out[StringName(str(key))] = int(facts[key])
	return out


static func score(ending: HllEnding, scope: HllEndingRules.Scope) -> int:
	var total := ending.requirements.size() * REQUIREMENT_BONUS
	for axis: Variant in ending.affinity:
		total += int(ending.affinity[axis]) * int(scope.axes.get(StringName(str(axis)), 0))
	return total


static func judge(catalogue: HllEndingCatalogue, scope: HllEndingRules.Scope) -> Verdict:
	var verdict := Verdict.new()
	var fallback := catalogue.fallback_id()
	if fallback == &"":
		verdict.problem = "the catalogue has no single fallback ending"
		return verdict
	for id in catalogue.ending_ids():
		var ending := catalogue.ending(id)
		if ending.fallback or not HllEndingRules.all_hold(ending.requirements, scope):
			continue
		verdict.qualifying.append(
			{"id": id, "score": score(ending, scope), "priority": ending.priority}
		)
	verdict.qualifying.sort_custom(_better)
	if verdict.qualifying.is_empty():
		verdict.qualifying.append({"id": fallback, "score": 0, "priority": 0})
	verdict.ending = verdict.qualifying[0]["id"]
	verdict.score = int(verdict.qualifying[0]["score"])
	return verdict


## Judges the party of `reputation` with `facts`. Facts are checked first.
static func judge_party(
	catalogue: HllEndingCatalogue, reputation: HllReputation, facts: Dictionary
) -> Verdict:
	var problem := facts_problem(facts)
	if not problem.is_empty():
		var refused := Verdict.new()
		refused.problem = problem
		return refused
	return judge(catalogue, reputation.party_scope(normalized_facts(facts)))


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if int(a["score"]) != int(b["score"]):
		return int(a["score"]) > int(b["score"])
	if int(a["priority"]) != int(b["priority"]):
		return int(a["priority"]) > int(b["priority"])
	return String(a["id"]) < String(b["id"])
