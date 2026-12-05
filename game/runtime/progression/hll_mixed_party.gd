class_name HllMixedParty
extends RefCounted
## What a party of friends at different stages plays as (D085). The rule never refuses a
## party that can play at all:
##   - the scene is built for the youngest stage present, so nobody is shut out of content;
##   - a member within `max_peer_gap` stages of the youngest is a peer and plays at full
##     power;
##   - an older member beyond that gap is a mentor: their power is scaled down by
##     `mentor_power_scale` so a battle stays fair, and the youngest members get
##     `minor_assist_bonus` to their support moves while a mentor is present;
##   - every member keeps their own stage, looks and memories; only the scene and the power
##     for this session are decided here.
## The result is pure: the same stages and rules always give the same answer.

enum Status { OK, EMPTY, TOO_MANY, BAD_STAGE }

const MAX_PARTY: int = 6

var status: Status = Status.OK
var scene_stage: int = 0
var oldest_stage: int = 0
var mixed: bool = false
## actor -> {"role": "peer" | "mentor", "power_scale": float, "assist_bonus": float}
var members: Dictionary = {}


func ok() -> bool:
	return status == Status.OK


## `stages` maps actor id -> stage index. An empty, oversized or out-of-range party gives a
## result that is not `ok` and has no members.
static func resolve(rules: HllAgeRules, stages: Dictionary) -> HllMixedParty:
	var out := HllMixedParty.new()
	if stages.is_empty():
		out.status = Status.EMPTY
		return out
	if stages.size() > MAX_PARTY:
		out.status = Status.TOO_MANY
		return out
	var low := rules.final_index()
	var high := 0
	for actor: Variant in stages:
		var stage: Variant = stages[actor]
		if not stage is int or int(stage) < 0 or int(stage) > rules.final_index():
			out.status = Status.BAD_STAGE
			return out
		low = mini(low, int(stage))
		high = maxi(high, int(stage))
	out.scene_stage = low
	out.oldest_stage = high
	var has_mentor := high - low > rules.max_peer_gap
	out.mixed = high != low
	var actors: Array = stages.keys()
	actors.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for actor: Variant in actors:
		var gap := int(stages[actor]) - low
		var mentor := gap > rules.max_peer_gap
		out.members[actor] = {
			"role": &"mentor" if mentor else &"peer",
			"power_scale": rules.mentor_power_scale if mentor else 1.0,
			"assist_bonus": rules.minor_assist_bonus if has_mentor and gap == 0 else 0.0,
		}
	return out
