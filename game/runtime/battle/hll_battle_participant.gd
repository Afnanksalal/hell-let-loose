class_name HllBattleParticipant
extends RefCounted
## A party seat as the host registers it. `move_ids` is the already-filtered
## list of moves the baby may use (forgotten moves removed by the caller).

var id: StringName = &""
var display_name: String = ""
var max_hp: int = 60
var move_ids: Array[StringName] = []


static func make(
	seat_id: StringName, seat_name: String, hp: int, moves: Array[StringName]
) -> HllBattleParticipant:
	var seat := HllBattleParticipant.new()
	seat.id = seat_id
	seat.display_name = seat_name
	seat.max_hp = hp
	seat.move_ids = moves.duplicate()
	return seat
