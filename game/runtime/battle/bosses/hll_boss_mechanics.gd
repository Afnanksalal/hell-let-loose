class_name HllBossMechanics
extends RefCounted
## The boss mechanics by id. Each hand-designed boss has its own; `plain` belongs to
## generated monsters.

const IDS: Array[StringName] = [
	&"pair_swap",
	&"suction",
	&"bubble_bath",
	&"phylactery",
	&"sleep_song",
	&"swarm",
	&"mirror",
	&"lamp_cycle",
	&"plain",
]


## A fresh mechanic for `id`, or null when there is none of that name.
static func create(id: StringName) -> HllBossMechanic:
	match id:
		&"pair_swap":
			return HllMechPairSwap.new()
		&"suction":
			return HllMechSuction.new()
		&"bubble_bath":
			return HllMechBubbleBath.new()
		&"phylactery":
			return HllMechPhylactery.new()
		&"sleep_song":
			return HllMechSleepSong.new()
		&"swarm":
			return HllMechSwarm.new()
		&"mirror":
			return HllMechMirror.new()
		&"lamp_cycle":
			return HllMechLampCycle.new()
		&"plain":
			return HllMechPlain.new()
	return null
