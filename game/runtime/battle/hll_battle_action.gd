class_name HllBattleAction
extends RefCounted
## One accepted party action for the current round.
##
## `accuracy` is the rhythm result of the move's own chart. `defense_accuracy`
## is the result of the defense lane step used when the enemy hits this baby
## this round. Both arrive as bounded values in 0..1.

var actor_id: StringName = &""
var move_id: StringName = &""
var target_id: StringName = &""
var accuracy: float = 0.0
var defense_accuracy: float = 0.0
var crit: bool = false
var received_msec: int = 0
