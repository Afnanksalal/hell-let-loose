class_name HllEndingHandoff
extends RefCounted
## Ends a generation with the ending the party earned. `finish` checks the verdict and the
## epilogue, records the ending and the epilogue text in the reputation's `final` record,
## writes the reputation section into a copy of the save payload and asks the generation
## handoff to begin with the ending's id. If the handoff refuses, the `final` record is
## taken back, so the reputation is exactly as before and the ending can be tried again.
## Once a handoff has begun, the reputation is closed and takes no more reports.

enum Status {
	STARTED,
	NO_VERDICT,
	BAD_EPILOGUE,
	ALREADY_ENDED,
	BAD_GENERATION,
	TRANSITION_REFUSED,
}


## The answer to one handoff.
class Result:
	extends RefCounted
	var status: HllEndingHandoff.Status = HllEndingHandoff.Status.NO_VERDICT
	var message: String = ""
	## The status the generation handoff answered, or -1 when it was not asked.
	var transition_status: int = -1
	## The payload the handoff saved, when it began.
	var payload: Dictionary = {}

	func ok() -> bool:
		return status == HllEndingHandoff.Status.STARTED


static func finish(
	path: String,
	payload: Dictionary,
	reputation: HllReputation,
	verdict: HllEndingJudge.Verdict,
	epilogue: HllEndingComposer.Epilogue,
	generation: int,
	transition: HllEndingTransition
) -> Result:
	var out := Result.new()
	var problem := _problem(out, reputation, verdict, epilogue, generation)
	if not problem.is_empty():
		out.message = problem
		return out
	var lines := epilogue.plain_lines()
	reputation.final = {
		"ending": String(verdict.ending),
		"generation": generation,
		"lines": lines.slice(0, HllReputation.MAX_FINAL_LINES),
	}
	var sent := payload.duplicate(true)
	sent[HllReputation.SECTION] = reputation.to_dict()
	var answer := transition.begin(path, sent, verdict.ending)
	out.transition_status = int(answer["status"])
	if not bool(answer["ok"]):
		reputation.final = {}
		out.status = Status.TRANSITION_REFUSED
		out.message = String(answer["message"])
		return out
	out.status = Status.STARTED
	out.payload = answer["payload"]
	return out


static func _problem(
	out: Result,
	reputation: HllReputation,
	verdict: HllEndingJudge.Verdict,
	epilogue: HllEndingComposer.Epilogue,
	generation: int
) -> String:
	if verdict == null or not verdict.ok():
		out.status = Status.NO_VERDICT
		return "there is no earned ending"
	if epilogue == null or not epilogue.ok() or epilogue.ending != verdict.ending:
		out.status = Status.BAD_EPILOGUE
		return "the epilogue does not belong to the earned ending"
	if reputation == null or not reputation.final.is_empty():
		out.status = Status.ALREADY_ENDED
		return "this generation has already ended"
	if generation < 1 or generation > 10000:
		out.status = Status.BAD_GENERATION
		return "generation must be 1..10000"
	return ""
