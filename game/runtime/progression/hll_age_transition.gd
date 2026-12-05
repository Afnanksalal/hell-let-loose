class_name HllAgeTransition
extends RefCounted
## Moves one character to the next aging stage when HllAgeRules agrees (D084). The step
## writes only the character's stage in HllLegacy, a `stage_<actor>` quality and one journal
## entry. It reads and writes nothing of the character's name, looks, unlocks, memories,
## collections or items, so identity and data are the same before and after.

enum Status { ADVANCED, UNKNOWN_ACTOR, NOT_YET }

const QUALITY_PREFIX: String = "stage_"
const JOURNAL_KIND: StringName = &"age"

var status: Status = Status.NOT_YET
var check: HllAgeRules.Check = HllAgeRules.Check.WRONG_PHASE
var from_stage: int = -1
var to_stage: int = -1


func advanced() -> bool:
	return status == Status.ADVANCED


## Tries one step for `actor` at `phase`. A refusal changes nothing and `check` says why.
static func try_advance(
	rules: HllAgeRules, legacy: HllLegacy, actor: StringName, state: CampaignState, phase: Phase.Id
) -> HllAgeTransition:
	var out := HllAgeTransition.new()
	if not legacy.stages.has(actor):
		out.status = Status.UNKNOWN_ACTOR
		return out
	var stage := legacy.stage_of(actor)
	out.from_stage = stage
	out.check = rules.check(
		stage,
		float(state.get_q(HllMemory.AGE_QUALITY, 0.0)),
		HllAgeRules.count_milestones(state),
		state.day_index - legacy.since_day_of(actor),
		phase
	)
	if out.check != HllAgeRules.Check.READY:
		return out
	legacy.stages[actor] = {"stage": stage + 1, "since_day": state.day_index}
	state.set_q(StringName(QUALITY_PREFIX + String(actor)), stage + 1)
	state.log_event(JOURNAL_KIND, actor, {"from": stage, "to": stage + 1})
	out.to_stage = stage + 1
	out.status = Status.ADVANCED
	return out
