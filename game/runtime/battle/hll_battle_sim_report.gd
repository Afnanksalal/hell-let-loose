class_name HllBattleSimReport
extends RefCounted
## Result of one simulated battle. `problems` lists every broken invariant;
## an empty list means the run was clean.

var seed_value: int = 0
var party_size: int = 0
var enemy_id: StringName = &""
var outcome: StringName = &""
var rounds: int = 0
var accepted: int = 0
var rejected: int = 0
var digest: int = 0
var event_count: int = 0
var problems: Array[String] = []
