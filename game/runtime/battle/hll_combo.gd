class_name HllCombo
extends Resource
## A cooperative pairing. When two different party members land `move_a` and
## `move_b` in the same round, the combo fires once, right after the second
## move resolves. Effects are explicit so the log shows cause and effect.

@export var id: StringName = &""
@export var display_name: String = ""
@export var move_a: StringName = &""
@export var move_b: StringName = &""
## Flat damage to the enemy, ignoring its guard.
@export var bonus_damage: int = 0
## Healing given to each of the two participants.
@export var bonus_heal: int = 0
@export var status_id: StringName = &""
## Opens the enemy's guard and cancels a charged surge.
@export var breaks_guard: bool = false
@export_multiline var flavor: String = ""


func matches(first: StringName, second: StringName) -> bool:
	return (first == move_a and second == move_b) or (first == move_b and second == move_a)
