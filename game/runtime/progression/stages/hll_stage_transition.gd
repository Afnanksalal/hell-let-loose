class_name HllStageTransition
extends RefCounted
## Moves one character to the next life stage when play says they are ready (D151). It is
## the one aging path of the game (D221) and writes three things: the stage in HllLegacy, a
## `stage_<actor>` quality and one `age` journal entry. It also records the signals the new
## stage starts from in the stage book. It never reads or writes a name, a look, an unlock, a
## memory, a collection or an item. A refusal leaves the character as they were; the one thing
## a first look may do is note the signals the current stage starts from.

enum Status { ADVANCED, UNKNOWN_ACTOR, WRONG_PHASE, DATA_MISMATCH, NOT_YET }

const QUALITY_PREFIX: String = "stage_"
const JOURNAL_KIND: StringName = &"age"

var status: Status = Status.NOT_YET
var pacing: HllStagePacing.Result = null
var from_stage: int = -1
var to_stage: int = -1


func advanced() -> bool:
	return status == Status.ADVANCED


## One step for `actor` at `phase`, with `now` the campaign's current signals.
static func try_advance(
	catalogue: HllStageCatalogue,
	rules: HllAgeRules,
	legacy: HllLegacy,
	book: HllStageBook,
	actor: StringName,
	state: CampaignState,
	now: HllStageSignals,
	phase: Phase.Id
) -> HllStageTransition:
	var out := HllStageTransition.new()
	if not legacy.stages.has(actor):
		out.status = Status.UNKNOWN_ACTOR
		return out
	if not catalogue.is_valid() or catalogue.count() != rules.stage_count():
		out.status = Status.DATA_MISMATCH
		return out
	var stage := legacy.stage_of(actor)
	out.from_stage = stage
	var profile := catalogue.at(stage)
	if profile == null:
		out.status = Status.DATA_MISMATCH
		return out
	var gained := now.gained_since(book.baseline_for(actor, stage, now))
	out.pacing = HllStagePacing.evaluate(
		profile,
		stage >= catalogue.final_index(),
		gained,
		HllStagePacing.arcs_done_in(profile, state),
		state.day_index - legacy.since_day_of(actor)
	)
	if phase != rules.boundary:
		out.status = Status.WRONG_PHASE
		return out
	if not out.pacing.ready():
		return out
	legacy.stages[actor] = {"stage": stage + 1, "since_day": state.day_index}
	state.set_q(StringName(QUALITY_PREFIX + String(actor)), stage + 1)
	state.log_event(JOURNAL_KIND, actor, {"from": stage, "to": stage + 1})
	book.enter_stage(actor, stage + 1, now)
	out.to_stage = stage + 1
	out.status = Status.ADVANCED
	return out
