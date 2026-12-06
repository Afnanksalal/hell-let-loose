class_name HllBossPart
extends Resource
## One piece the enemy generator builds a monster from. A monster has a BODY, a
## TRAIT, an ABILITY, a WEAKNESS and a QUIRK.
##
## BODY: `hp` and `look`. TRAIT: `hp_mult`, `power_mult`, and an optional `status`
## the monster's moves can leave behind. ABILITY: `move` (the attack) and its
## `telegraph`. WEAKNESS: `weakness_move`, a baby move id. QUIRK: `effect` (what it does
## each round, see HllQuirks), `strength`, and `bark`.
##
## `word` is the part's contribution to the monster's name. `unlock_id` gates the part
## behind a discovery; empty means always available.

enum Kind { BODY, TRAIT, ABILITY, WEAKNESS, QUIRK }

@export var id: StringName = &""
@export var kind: Kind = Kind.BODY
@export var word: String = ""
@export var unlock_id: StringName = &""
@export var hp: int = 60
@export var look: StringName = &""
@export var hp_mult: float = 1.0
@export var power_mult: float = 1.0
@export var status: HllStatus = null
@export var move: HllMove = null
@export var telegraph: String = ""
@export var sequence_id: StringName = &""
@export var weakness_move: StringName = &""
@export var effect: StringName = &""
@export var strength: int = 0
@export var bark: String = ""
@export var tags: Array[StringName] = []
