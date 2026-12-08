class_name HllStagePacing
extends RefCounted
## How long a stage lasts, worked out from play (D151, D152). Never a fixed day count.
##
## Progress is the weighted share of each signal's target that the character has gained inside
## the stage (milestones, memories, story, mastery; the target of a signal is data), plus the
## stage's arcs. The need is read from the stage's pacing curve at the day in stage: it starts
## at the full target on the earliest day and eases to the stage's floor, so a slow player
## still grows up while a very engaged one is ready earlier but never before `min_days`. The
## floor stays above zero, so time alone never advances anyone. A stage with arcs also needs
## `arcs_required` of them done, whatever the progress. The teen stage uses this to be a slow
## burn: long minimum, a floor near the full target and three arcs of its own.

enum Check { READY, FINAL_STAGE, TOO_SOON, NEEDS_PROGRESS, NEEDS_ARCS }

const ARC_PREFIX: String = "arc_"


## What `evaluate` found.
class Result:
	extends RefCounted
	var check: HllStagePacing.Check = HllStagePacing.Check.FINAL_STAGE
	var progress: float = 0.0
	var need: float = 1.0
	var arcs_done: int = 0
	var days: int = 0

	func ready() -> bool:
		return check == HllStagePacing.Check.READY


## The need at `days` in the stage: the curve's value at that day, or the floor after it.
static func need_at(profile: HllStageProfile, days: int) -> float:
	var points := profile.curve
	if days <= int((points[0] as Array)[0]):
		return float((points[0] as Array)[1])
	for i in range(1, points.size()):
		var after := points[i] as Array
		if days <= int(after[0]):
			var before := points[i - 1] as Array
			var span := float(int(after[0]) - int(before[0]))
			var along := float(days - int(before[0])) / span
			return lerpf(float(before[1]), float(after[1]), along)
	return minf(profile.floor_need, float((points.back() as Array)[1]))


## The weighted share (0..1) of the stage's targets met by what was gained, with arcs.
static func progress_of(profile: HllStageProfile, gained: HllStageSignals, arcs_done: int) -> float:
	var total := 0.0
	var met := 0.0
	for name: StringName in HllStageProfile.SIGNALS:
		var weight := float(profile.weights.get(name, 0.0))
		var target := float(profile.targets.get(name, 0.0))
		if weight <= 0.0 or target <= 0.0:
			continue
		total += weight
		met += weight * minf(gained.value_of(name) / target, 1.0)
	var arc_weight := float(profile.weights.get(&"arcs", 0.0))
	if arc_weight > 0.0 and profile.arcs_required > 0:
		total += arc_weight
		met += arc_weight * minf(float(arcs_done) / float(profile.arcs_required), 1.0)
	return met / total if total > 0.0 else 0.0


## Arcs of `profile` that are done: a campaign flag `arc_<id>` is set.
static func arcs_done_in(profile: HllStageProfile, state: CampaignState) -> int:
	var done := 0
	for id in profile.arc_ids():
		if state.has_flag(StringName(ARC_PREFIX + String(id))):
			done += 1
	return done


## Whether a character at the profile's stage, `days` into it, may move on. The final stage
## never moves on. The check is the only thing it decides; the boundary (dawn) and writing
## the new stage belong to HllStageTransition.
static func evaluate(
	profile: HllStageProfile, is_final: bool, gained: HllStageSignals, arcs_done: int, days: int
) -> Result:
	var out := Result.new()
	out.days = maxi(days, 0)
	out.arcs_done = arcs_done
	if is_final:
		return out
	out.progress = progress_of(profile, gained, arcs_done)
	out.need = need_at(profile, out.days)
	if out.days < profile.min_days:
		out.check = Check.TOO_SOON
	elif arcs_done < profile.arcs_required:
		out.check = Check.NEEDS_ARCS
	elif out.progress + 0.000001 < out.need:
		out.check = Check.NEEDS_PROGRESS
	else:
		out.check = Check.READY
	return out
