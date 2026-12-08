class_name HllBattleIntent
extends RefCounted
## What the enemy will do this round, published before the party plans.
## ATTACK uses `move_id` on `target_id`. SURGE hits the whole party and can be
## staggered by a team combo. The enemy acts after every party action.

enum Kind { ATTACK, SURGE }

var kind: Kind = Kind.ATTACK
var round_number: int = 0
var move_id: StringName = &""
var target_id: StringName = &""
var label: String = ""
## Set when a combo cancels a surge; the enemy loses its main action.
var staggered: bool = false


func to_dict() -> Dictionary:
	return {
		"kind": kind,
		"round": round_number,
		"move": move_id,
		"target": target_id,
		"label": label,
		"staggered": staggered,
	}
