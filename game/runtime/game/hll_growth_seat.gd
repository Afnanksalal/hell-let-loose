class_name HllGrowthSeat
extends RefCounted
## Who this peer is in the game right now, as HllGrowthDesk needs it: whether it decides
## (solo or the host), whether the game is co-op, the phase, the baby it plays, the babies
## of the party and which peer plays which baby. HllGame builds a fresh one for each call,
## so the desk never holds on to the game itself.

var authority: bool = true
var coop: bool = false
var phase: Phase.Id = Phase.Id.DAY
## The baby this peer plays (&"" for a helper with none).
var me: StringName = &""
## The babies that play: the one solo baby, or every baby of a co-op party.
var actors: Array[StringName] = []
## baby id -> peer id, in a co-op game.
var owners: Dictionary = {}


## The baby `peer_id` plays, or &"" for a helper.
func baby_of(peer_id: int) -> StringName:
	for baby: Variant in owners:
		if int(owners[baby]) == peer_id:
			return StringName(baby)
	return &""
