class_name HllBossPhase
extends Resource
## One stage of a boss fight. The boss enters it when its hp share falls below
## `enter_below` (the first phase uses 1.0).
##
## `weakness` is the baby move that hurts it most here. `weak_combos` are the team
## combos that expose its weak point: two babies must land them in the same round.
## A solo baby has no partner, so a landed `weakness` move exposes it instead.
## `params` tunes the boss mechanic for this phase. `sequence_ids` name the fight
## sequences the boss may ask for while in this phase.

@export var id: StringName = &""
@export var display_name: String = ""
@export_range(0.0, 1.0) var enter_below: float = 1.0
@export var enter_line: String = ""
@export_range(0.05, 1.0) var guard_mult: float = 1.0
@export var guard_break_rounds: int = 2
@export var weakness: StringName = &""
@export var weak_combos: Array[StringName] = []
@export var moves: Array[HllBossMove] = []
@export var sequence_ids: Array[StringName] = []
@export var params: Dictionary = {}
