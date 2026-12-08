class_name HllEffectsResult
extends RefCounted
## The answer to a change in the effects: a refusal with its reason, or the events it caused.
##
## Event types, each with the fields shown:
## - `effect_discovered` {actor, rule, state}: the first time a rule fires in this save.
## - `effect_gained`, `effect_intensified`, `effect_refreshed`, `effect_extended`
##   {actor, state, level, nights, rule, line}: a state arrived or grew.
## - `effect_ignored` {actor, state, rule}: the baby already has it and it does not stack, or
##   the baby holds as many states as it can.
## - `effect_combo` {actor, state, level, line}: two states fused into a combo state.
## - `effect_prevented` {actor, rule, by}: counterplay stopped a rule before the night.
## - `effect_missed` {actor, rule}: the rule's seeded roll did not pass.
## - `effect_crowded` {actor, rule}: more rules fired than a night has room for.
## - `effect_cured`, `effect_eased` {actor, state, by, line}: an activity got rid of a state
##   or took nights off it.
## - `effect_used` {actor, state, nights}, `effect_expired` {actor, state, line}: a night
##   passed.
## - `effect_reset` {actor, state}: a household event ended a state.

var problem: String = ""
var events: Array[Dictionary] = []


static func refuse(reason: String) -> HllEffectsResult:
	var out := HllEffectsResult.new()
	out.problem = reason
	return out


func ok() -> bool:
	return problem.is_empty()


## Events of one type, in order.
func of_type(type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in events:
		if event["type"] == type:
			out.append(event)
	return out
