class_name HllAffix
extends HllItemPart
## A modifier that goes in front of (prefix) or after (suffix) an item's name and changes
## its power. `display_name` is the word the name uses: "Soggy" or "Sogginess" (the name
## grammar adds "of").

const PREFIX: StringName = &"prefix"
const SUFFIX: StringName = &"suffix"
const KINDS: Array[StringName] = [&"gear", &"skill", &"cosmetic"]

@export var position: StringName = PREFIX
## Item kinds it may modify: gear, skill, cosmetic.
@export var applies_to: PackedStringArray = PackedStringArray()
## Lowest rarity rank that can roll it.
@export_range(0, 4) var min_rarity: int = 0
@export_range(-5, 10) var power_mod: int = 0
## Affixes of one group never share an item, so "Soggy" and "Slimy" cannot both appear.
@export var group: StringName = &""
