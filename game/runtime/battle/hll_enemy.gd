class_name HllEnemy
extends Resource
## A haunting to fight. `weakness` is a move id that deals extra damage to it.

@export var id: StringName = &""
@export var display_name: String = ""
@export var hp: int = 100
@export var moves: Array[HllMove] = []
@export var weakness: StringName = &""
@export var look: StringName = &"sock"
@export_multiline var flavor: String = ""
