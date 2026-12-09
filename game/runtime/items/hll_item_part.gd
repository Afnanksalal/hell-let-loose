class_name HllItemPart
extends Resource
## The shared shape of every part the item generator builds from (D140): an id, the text
## the player reads, the age stages it can appear in, the unlock that opens it and the
## tags crafting and the generator use to match parts to each other.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var flavor: String = ""
## First and last stage (0 baby to 4 adult) in which the part can be found or made.
@export_range(0, 4) var min_stage: int = 0
@export_range(0, 4) var max_stage: int = 4
## An unlock id (HllUnlocks) that must be granted first, or empty for none.
@export var unlock_id: StringName = &""
@export var tags: PackedStringArray = PackedStringArray()
## Icon file under res://assets/ui/ (no extension), or empty to use the part's own id in its kind's
## folder (assets/ui/items/<folder>/<id>.png). Older data without this field keeps working.
@export var icon: String = ""
## Relative chance among the parts that fit (1 to 100).
@export_range(1, 100) var weight: int = 10


func available_at(stage: int) -> bool:
	return stage >= min_stage and stage <= max_stage


func has_tag(tag: String) -> bool:
	return tags.has(tag)
