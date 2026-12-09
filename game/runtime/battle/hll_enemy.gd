class_name HllEnemy
extends Resource
## A haunting to fight. `weakness` is a move id that deals extra damage to it.
##
## Optional behavior: while guarded, damage taken is multiplied by
## `guard_mult` (1.0 = no guard). A team combo opens the guard for
## `guard_break_rounds` rounds. Every `surge_every`-th round the enemy
## telegraphs a surge that hits the whole party for `surge_power`; a combo that
## round staggers it.

@export var id: StringName = &""
@export var display_name: String = ""
@export var hp: int = 100
@export var moves: Array[HllMove] = []
@export var weakness: StringName = &""
@export var look: StringName = &"sock"
## The ids of the parts a generated minion was built from, in HllBossPart.Kind order (body,
## trait, ability, weakness, quirk). Empty for a hand-made enemy. The minion rig draws them.
@export var parts: PackedStringArray = PackedStringArray()
@export var guard_mult: float = 1.0
@export var guard_break_rounds: int = 2
@export var surge_every: int = 0
@export var surge_power: int = 0
@export var surge_name: String = ""
@export_multiline var flavor: String = ""
