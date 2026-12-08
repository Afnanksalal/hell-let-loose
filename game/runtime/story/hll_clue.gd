class_name HllClue
extends Resource
## One discoverable fact. It stays out of the journal view until a storylet effect
## `discover`s it, so an undiscovered branch is never shown.

enum Scope { SHARED, PERSONAL }

@export var id: StringName = &""
## The objective this clue points at, or empty for a clue that only adds colour.
@export var objective: StringName = &""
## SHARED clues belong to the whole party. PERSONAL clues only show for the character
## who found them.
@export var scope: Scope = Scope.SHARED
@export var title: String = ""
@export_multiline var text: String = ""
