class_name HllBossVariant
extends RefCounted
## A twist the enemy generator puts on a hand-designed boss for one fight: a new name,
## more or less hp, one extra move in every phase, and a quirk. The boss keeps its
## phases, mechanic and weak point.

var key: StringName = &""
var display_name: String = ""
var hp_mult: float = 1.0
var extra_move: HllBossMove = null
var extra_status: HllStatus = null
var weakness_move: StringName = &""
var quirk_effect: StringName = &""
var quirk_strength: int = 0
var quirk_bark: String = ""
var part_ids: Array[StringName] = []
