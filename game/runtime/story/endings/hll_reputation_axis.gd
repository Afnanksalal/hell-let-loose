class_name HllReputationAxis
extends Resource
## One reputation axis, such as chaos or kindness. Values run from -1000 to 1000 and start
## at 0. The words describe the two ends, for epilogue lines that name a baby's trait.

@export var id: StringName = &""
@export var title: String = ""
## A word for a baby far below zero on this axis ("gentle" for chaos).
@export var low_word: String = ""
## A word for a baby far above zero on this axis ("chaotic" for chaos).
@export var high_word: String = ""
