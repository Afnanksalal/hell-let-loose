class_name HllBattleFighter
extends RefCounted
## Mutable battle state for one fighter. Owned by HllBattleEngine only.

var id: StringName = &""
var display_name: String = ""
var side: StringName = &"party"
var hp: int = 1
var max_hp: int = 1
## status id -> remaining rounds
var statuses: Dictionary = {}
var move_ids: Array[StringName] = []
var weakness: StringName = &""
var downed: bool = false
var downed_rounds: int = 0
var self_calms_left: int = 1
var idle_streak: int = 0
var away: bool = false


func alive() -> bool:
	return hp > 0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"side": side,
		"hp": hp,
		"max_hp": max_hp,
		"statuses": statuses.duplicate(),
		"downed": downed,
		"downed_rounds": downed_rounds,
		"idle_streak": idle_streak,
		"away": away,
	}
