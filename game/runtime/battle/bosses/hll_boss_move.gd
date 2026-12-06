class_name HllBossMove
extends Resource
## One thing a boss can announce for its turn. An ATTACK uses an engine move on one baby.
## A SURGE hits the whole party and a team combo staggers it. `telegraph` is the line
## the party reads before it plans. An ATTACK telegraph holds one %s for the target's
## name, a SURGE telegraph holds none.
##
## `tag` lets a mechanic find the move it wants to force (for example a burst once a
## counter is full). `counters` lists baby moves this move is built to answer: a boss
## that has seen the party lean on one of them reaches for it more often.

enum Kind { ATTACK, SURGE }

@export var id: StringName = &""
@export var kind: Kind = Kind.ATTACK
@export var move: HllMove = null
@export var surge_power: int = 0
@export var surge_name: String = ""
@export var telegraph: String = ""
@export var weight: int = 1
@export var tag: StringName = &""
@export var min_party: int = 1
@export var counters: Array[StringName] = []
