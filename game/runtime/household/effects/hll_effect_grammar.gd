class_name HllEffectGrammar
extends Resource
## The parts the narrator builds a night's lines from (D136): an opener, the state's own gain
## line and a closer. Each pool is used up before any entry repeats. One Resource, `narration`,
## in game/data/effects/grammar.

const POOL_OPENER: StringName = &"opener"
const POOL_CLOSER: StringName = &"closer"
const POOL_COMBO: StringName = &"combo"
const POOL_CURE: StringName = &"cure"
const POOL_FADE: StringName = &"fade"
const MIN_POOL: int = 6
const POOLS: Array[StringName] = [POOL_OPENER, POOL_CLOSER, POOL_COMBO, POOL_CURE, POOL_FADE]

@export var id: StringName = &""
## Start of a gain line.
@export var openers: Array[String] = []
## End of a gain line.
@export var closers: Array[String] = []
## Said when two states fuse. `{combo}` is the new state's name, `{baby}` the baby.
@export var combo_lines: Array[String] = []
## Said when a cure works. `{baby}` and `{state}`.
@export var cure_lines: Array[String] = []
## Said when a state runs out. `{baby}` and `{state}`.
@export var fade_lines: Array[String] = []


## The entries of a pool, by pool id.
func pool(pool_id: StringName) -> Array[String]:
	match pool_id:
		POOL_OPENER:
			return openers
		POOL_CLOSER:
			return closers
		POOL_COMBO:
			return combo_lines
		POOL_CURE:
			return cure_lines
		POOL_FADE:
			return fade_lines
	return []
