class_name HllReputationAction
extends Resource
## One thing the party can do that the world remembers. The rest of the game reports a
## trigger (for example "household.verb.break_vase" or "battle.boss.defeated"); the
## action that lists it moves the reputation axes of the actor and the party, counts its
## tags and becomes a memory the epilogue can quote.

enum Source { HOUSEHOLD, BATTLE, STORY }

@export var id: StringName = &""
@export var source: Source = Source.HOUSEHOLD
## Trigger names the game reports. Each trigger belongs to exactly one action.
@export var triggers: Array[StringName] = []
## axis id -> change, each inside -50..50.
@export var deltas: Dictionary = {}
@export var tags: Array[StringName] = []
## How many times one actor may count this action in one day. Repeats past it change
## nothing, so farming one action cannot decide an ending.
@export var daily_cap: int = 3
## A short name of the deed for epilogue lines ("the Great Crayon Feast").
@export var memory: String = ""
