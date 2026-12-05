class_name HllStatus
extends Resource
## A timed condition on a fighter. `turns` counts the holder's own turns.

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon_text: String = ""
@export var turns: int = 3
@export var per_turn_damage: int = 0
@export var per_turn_heal: int = 0
@export var damage_out_mult: float = 1.0
@export var damage_in_mult: float = 1.0
@export_multiline var flavor: String = ""
