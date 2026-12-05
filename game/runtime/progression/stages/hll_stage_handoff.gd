class_name HllStageHandoff
extends RefCounted
## Hands the game to the next generation and brings the old one along as grown-ups (D156).
##
## It uses the archive, verify, commit step of HllGenerationTransition unchanged and adds the
## stage side around it, in this order:
##   1. the stage and elder data must be valid;
##   2. the next generation's stage book is derived from the finished save and checked against
##      its schema (nothing is written yet);
##   3. HllGenerationTransition.begin archives, verifies and commits the new save.
## A failure in step 1 or 2 stops before the transition starts. A failure inside the transition
## has the same guarantees as before (the old save stays, or is restored from the archive), and
## no stage book is returned, so the integrator has nothing to save for a generation that did
## not start. On success `section` is the `stages` section of the new generation, ready to be
## saved with it.
##
## What carries is cosmetic only: the heirlooms the transition already writes, each marked with
## the generation it came from. The elders carry names, personality and memory, never power,
## items, upgrades or resources; `HllStageBook` has no field for them.

enum Status { STARTED, BAD_DATA, BAD_SECTION, TRANSITION_FAILED }


class Result:
	extends RefCounted
	var status: HllStageHandoff.Status = HllStageHandoff.Status.BAD_DATA
	var message: String = ""
	## The transition's own result; null when it never ran.
	var transition: HllGenerationTransition.Result = null
	## The next generation's stage book and its saved form; empty unless STARTED.
	var book: HllStageBook = null
	var section: Dictionary = {}

	func ok() -> bool:
		return status == HllStageHandoff.Status.STARTED


static func hand_over(
	transition: HllGenerationTransition,
	catalogue: HllStageCatalogue,
	config: HllElderConfig,
	path: String,
	payload: Dictionary,
	ending: StringName,
	old_book: HllStageBook
) -> Result:
	var out := Result.new()
	if not catalogue.is_valid() or not config.is_valid():
		out.message = "the stage or elder data is invalid"
		return out
	if catalogue.count() != transition.ages.stage_count():
		out.message = "the stage catalogue and the age rules disagree"
		return out
	var next_book := HllElderCast.derive(
		HllSaveCodec.plain_data(payload), old_book, catalogue, config
	)
	var section := next_book.to_dict()
	var problem := HllStageBook.problem_with(HllSaveCodec.plain_data(section))
	if not problem.is_empty():
		out.status = Status.BAD_SECTION
		out.message = problem
		return out
	out.transition = transition.begin(path, payload, ending)
	if not out.transition.ok():
		out.status = Status.TRANSITION_FAILED
		out.message = out.transition.message
		return out
	out.status = Status.STARTED
	out.book = next_book
	out.section = section
	return out
