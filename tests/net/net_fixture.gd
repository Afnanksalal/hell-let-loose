class_name HllNetFixture
extends RefCounted
## Builders shared by the network tests that need a battle or a hit log.

const MOVE: StringName = &"diaper_bomb"
const ENEMY: StringName = &"sock_monster"


## A hit log for a chart, as a client would send it: one entry per note in beat order, each
## at the time of its note, all with the same weight.
static func hits_for(chart: Array, weight: float = 1.0) -> Array:
	var beats: Array[float] = []
	for note: Dictionary in chart:
		beats.append(float(note["beat"]))
	beats.sort()
	var hits: Array = []
	for beat in beats:
		hits.append({"t": beat * HllNetBattle.SECONDS_PER_BEAT, "w": weight})
	return hits


static func chart(engine: HllBattleEngine, move_id: StringName = MOVE) -> Array:
	return HllBattleData.chart_for(engine.move_data(move_id), engine.round_number)


## The party seat ids the fixture engine uses for `size` players.
static func seat(index: int) -> StringName:
	return StringName("baby_%d" % index)


## Moves the session to NIGHT on the host (DAY, SUNSET, NIGHT).
static func to_night(rig: HllTestRig) -> void:
	rig.host_session.start()
	rig.host_session.advance()
	rig.host_session.advance()
