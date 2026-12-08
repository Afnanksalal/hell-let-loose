class_name HllWorldHooks
extends RefCounted
## The small seam between the world and the systems that feed it (D195). It translates
## what the household and the phase machine already report into discovery events, so
## neither of them has to know about the world. The host builds one and connects it:
##
##   hooks.bind_phase_machine(machine)         # a new day starts when DAY begins
##   hooks.on_verb(&"take", &"toy")            # after the host accepts a household verb
##   hooks.on_night_outcome(&"won")            # when a night ends
##
## Every method returns the discoveries it caused, so the host can announce them.

## Household verb -> the discovery event it counts as.
const VERB_EVENTS: Dictionary = {
	&"take": &"took_item",
	&"eat": &"ate_snack",
	&"feed_dog": &"fed_dog",
	&"pet_dog": &"petted_dog",
	&"hug": &"hugged",
	&"nap": &"napped",
	&"break_vase": &"broke_vase",
	&"climb": &"climbed",
	&"assist": &"helped_parent",
	&"hide": &"hid",
}
## Night outcome -> event.
const OUTCOME_EVENTS: Dictionary = {
	&"won": &"fight_won",
	&"lost": &"fight_lost",
	&"clean": &"sneaked_past_parent",
}

var world: HllWorld
## Discoveries made since the host last asked.
var announcements: Array[Dictionary] = []


func _init(p_world: HllWorld) -> void:
	world = p_world


func bind_phase_machine(machine: HllPhaseMachine) -> void:
	if not machine.phase_changed.is_connected(_on_phase_changed):
		machine.phase_changed.connect(_on_phase_changed)


func on_verb(verb: StringName, _what: StringName = &"") -> Array[Dictionary]:
	var event: StringName = VERB_EVENTS.get(verb, &"")
	if event == &"" or not world.tree.has_event(event):
		return []
	return _collect(world.record(event, 1))


func on_night_outcome(outcome: StringName) -> Array[Dictionary]:
	var event: StringName = OUTCOME_EVENTS.get(outcome, &"")
	if event == &"" or not world.tree.has_event(event):
		return []
	return _collect(world.record(event, 1))


## Takes the discoveries that have not been shown yet.
func take_announcements() -> Array[Dictionary]:
	var out := announcements.duplicate()
	announcements.clear()
	var typed: Array[Dictionary] = []
	typed.assign(out)
	return typed


func _on_phase_changed(_from: Phase.Id, to: Phase.Id, day: int) -> void:
	if to == Phase.Id.DAY:
		world.begin_day(day)


func _collect(outcome: HllDiscoveryTree.Outcome) -> Array[Dictionary]:
	announcements.append_array(outcome.discoveries)
	return outcome.discoveries
