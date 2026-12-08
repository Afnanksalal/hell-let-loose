class_name HllVisitDesk
extends RefCounted
## What the visiting neighbour does and says in the game (D243), on the authority:
## - `invite`: the day's plan brings the neighbour of the plan to the house (HllVisitor), and
##   they greet the house with a line of the variety engine;
## - `note`: a baby waved or pranked at them. It is a deed for the baby (HllWorldDeeds.on_visit,
##   which feeds `household.neighbour.wave` / `.prank` and the neighbour's memory) and the
##   neighbour answers with a new line.
## The host has already checked the gesture (HllHouseHost), so a gesture arriving here is real.

var visitor: HllVisitor
var deeds: HllWorldDeeds
var variety: HllVariety
## The saved mood and line of a loaded game, used once by the next `invite` (D260).
var resumed: Dictionary = {}


func _init(p_visitor: HllVisitor, p_deeds: HllWorldDeeds, p_variety: HllVariety) -> void:
	visitor = p_visitor
	deeds = p_deeds
	variety = p_variety


## The neighbour of `plan` comes to the house on the plan's day, or nobody does.
func invite(campaign: CampaignState, plan: Dictionary) -> void:
	var id := deeds.visiting()
	var shown_name := String(deeds.world.memory.neighbour(id).get("name", ""))
	var problem := visitor.arrive(id, shown_name, int(plan.get("day", -1)))
	if id == &"" or not problem.is_empty():
		visitor.leave()
		return
	_say(HllVisitor.ARRIVAL_SECOND, campaign)
	# A day resumed halfway keeps the mood and the line the neighbour had (D260).
	if not resumed.is_empty():
		visitor.restore(resumed)
		resumed = {}


## A baby waved or pranked (`gesture`, see HllVisitor) at household second `second`.
func note(gesture: StringName, actor: StringName, second: int, campaign: CampaignState) -> void:
	if not HllVisitor.GESTURES.has(gesture) or visitor.day != campaign.day_index:
		return
	deeds.on_visit(gesture == HllVisitor.GESTURE_WAVE, actor, campaign.day_index)
	_say(second, campaign)


func _say(second: int, campaign: CampaignState) -> void:
	var line := variety.compose(&"neighbours", Phase.Id.DAY, campaign)
	if line != null:
		visitor.say(line.text, second)
