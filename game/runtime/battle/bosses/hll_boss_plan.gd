class_name HllBossPlan
extends RefCounted
## What the boss announced for one round, already localized and filled in. The party
## reads `label` and `sequence_id` before it plans.

var round_number: int = 0
var choice: HllBossMove = null
var surge: bool = false
var move_id: StringName = &""
var target_id: StringName = &""
var surge_power: int = 0
var surge_name: String = ""
var label: String = ""
var sequence_id: StringName = &""
var tag: StringName = &""


func to_dict() -> Dictionary:
	return {
		"round": round_number,
		"move": move_id,
		"target": target_id,
		"surge": surge,
		"surge_power": surge_power,
		"label": label,
		"sequence": sequence_id,
		"tag": tag,
	}
