class_name HllBattleRules
extends RefCounted
## Pure battle numbers shared by the engine and the scene: damage scaling,
## bounds on what a client may claim and the rule for a forgotten move.
## Nothing here touches nodes, the clock or random numbers.

const DMG_MIN := 0.4
const DMG_MAX := 1.5
## Damage multiplier on a defended enemy move at 0 and at 1 defense accuracy.
const DEFEND_WORST := 1.3
const DEFEND_BEST := 0.2
const CRIT_MULT := 1.5
const WEAK_MULT := 1.5
## Below this accuracy a buff or debuff fizzles.
const MIN_STATUS_ACCURACY := 0.25
## Each point of defense accuracy cuts the odds of a status landing by this much.
const DEFEND_STATUS_CUT := 0.75
## A move whose memory strength is below this is forgotten.
const FORGOTTEN_BELOW := 0.2


static func damage_for(power: float, accuracy: float) -> float:
	return power * lerpf(DMG_MIN, DMG_MAX, clampf(accuracy, 0.0, 1.0))


static func defended_scale(accuracy: float) -> float:
	return lerpf(DEFEND_WORST, DEFEND_BEST, clampf(accuracy, 0.0, 1.0))


## A rhythm result as the engine accepts it: finite and inside 0..1.
## Anything else (NaN, infinity) counts as a miss.
static func bounded_accuracy(value: float) -> float:
	if is_nan(value) or is_inf(value):
		return 0.0
	return clampf(value, 0.0, 1.0)


## A crit claim only stands with an accuracy the engine accepts for it.
static func bounded_crit(crit: bool, accuracy: float) -> bool:
	return crit and bounded_accuracy(accuracy) >= HllBattleEngine.CRIT_MIN_ACCURACY


## How strong the memory of a move is. The memory object is authoritative on the
## host; a peer without one reads the `mem_<id>` quality the host replicates.
static func move_strength(move_id: StringName, campaign: CampaignState, memory: HllMemory) -> float:
	if memory != null and memory.has_memory(move_id):
		return memory.strength_of(move_id)
	return float(campaign.get_q(StringName("mem_%s" % move_id), 1.0))


static func is_forgotten(move_id: StringName, campaign: CampaignState, memory: HllMemory) -> bool:
	return move_strength(move_id, campaign, memory) < FORGOTTEN_BELOW


## The moves a baby may still use, in their original order.
static func usable_move_ids(
	move_ids: Array[StringName], campaign: CampaignState, memory: HllMemory
) -> Array[StringName]:
	var usable: Array[StringName] = []
	for id in move_ids:
		if not is_forgotten(id, campaign, memory):
			usable.append(id)
	return usable
