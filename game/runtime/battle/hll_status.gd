class_name HllStatus
extends Resource
## A timed condition on a fighter. `turns` counts the holder's own rounds.
## Re-applying while active follows `stacking`. `cancels` lists statuses that
## are removed when this one lands.

enum Stacking { REFRESH, EXTEND, IGNORE }

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon_text: String = ""
@export var turns: int = 3
@export var per_turn_damage: int = 0
@export var per_turn_heal: int = 0
@export var damage_out_mult: float = 1.0
@export var damage_in_mult: float = 1.0
## REFRESH keeps the longer duration, EXTEND adds up to `max_turns`, IGNORE
## leaves the running status alone.
@export var stacking: Stacking = Stacking.REFRESH
@export var max_turns: int = 6
## Helpful statuses survive a cleanse; the rest are removed by healing moves.
@export var beneficial: bool = false
@export var cancels: Array[StringName] = []
@export_multiline var flavor: String = ""
