class_name HllObjective
extends Resource
## One thing the party is trying to do, as the journal shows it. An objective is
## opened and closed by storylet effects (`open`, `complete`, `fail`); the clues that
## point at it name it in `HllClue.objective`.

@export var id: StringName = &""
@export var title: String = ""
@export_multiline var text: String = ""
## How many of its clues finish the investigation. A party that missed one clue can
## still reach this with the others, so no single clue blocks the story.
@export var clues_needed: int = 1
