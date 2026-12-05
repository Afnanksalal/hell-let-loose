class_name HllDayPart
extends Resource
## One piece a day is built from: a kind of weather, a visitor, the parent's mood, an
## incident's culprit and so on. `slot` says what the piece is. The day generator picks
## one or more per slot, so the same pieces make a different day every time.

## Every slot, in the order the generator reads them.
const SLOTS: Array[StringName] = [
	&"weather",
	&"parent_mood",
	&"schedule",
	&"visitor",
	&"house_change",
	&"special_event",
	&"holiday",
	&"modifier",
	&"incident_who",
	&"incident_deed",
	&"incident_fallout",
	&"deed",
	&"name_first",
	&"name_last",
	&"neighbour_trait",
	&"house_mark",
	&"house_repair",
	&"heirloom",
]
const MAX_EFFECT: float = 10.0
const MAX_EFFECTS: int = 8

## Starts with its slot name, for example `weather_drizzle`.
@export var id: StringName = &""
@export var slot: StringName = &"weather"
@export var display_name: String = ""
@export_multiline var flavor: String = ""
## Relative chance of being picked before novelty is taken into account.
@export_range(0.01, 100.0) var weight: float = 1.0
## Labels this piece carries, and labels it cannot share a day with.
@export var tags: Array[StringName] = []
@export var avoid_tags: Array[StringName] = []
## An unlock that has to be open before this piece can appear.
@export var requires_unlock: StringName = &""
## `house_change` and `house_mark`: the room it happens in (`nursery`, `hall`, ...).
@export var room: StringName = &""
## `visitor`: the visitor is one of the neighbours, who remember the party.
@export var is_neighbour: bool = false
## `holiday`: the day of the year it falls on, 0 up to HllDayGenerator.YEAR_DAYS - 1.
@export var calendar_day: int = -1
## `deed`: how the neighbours feel about it, -10 (grudge) to 10 (fondly).
@export_range(-10, 10) var memory_weight: int = 0
## `house_mark`: whether the mark can be repaired. A repaired mark still leaves a scar.
@export var repairable: bool = true
## What the piece does to the day: numbers other systems read, such as `parent_alert`.
@export var effects: Dictionary = {}
