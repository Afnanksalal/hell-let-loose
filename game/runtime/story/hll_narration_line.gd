class_name HllNarrationLine
extends Resource
## One narrated line. It plays at most once per campaign, in `phase`, when its
## conditions hold and its optional triggers are met:
##   - `after_choice`: {"storylet": id, "index": n}, the party really chose that option
##     earlier. `{choice}` in the text becomes that option's label.
##   - `after_clue`: the clue has been discovered.
## `voice_id` names an audio asset for the voice track; empty means subtitles only.
## `{quality}` placeholders read the campaign, like storylet text.

@export var id: StringName = &""
@export var phase: Phase.Id = Phase.Id.DAY
@export var conditions: Array[Dictionary] = []
@export var after_choice: Dictionary = {}
@export var after_clue: StringName = &""
@export var priority: int = 0
@export var voice_id: StringName = &""
@export_multiline var text: String = ""
