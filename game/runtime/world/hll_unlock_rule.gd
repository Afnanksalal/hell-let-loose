class_name HllUnlockRule
extends Resource
## One thing the party can discover: a room, a neighbourhood area, a verb, a recipe,
## a fight type or a boss. It opens when the party has done something, never because
## days went by: a rule is either `starting` or names the `event` that counts toward it.

const CATEGORIES: Array[StringName] = [&"room", &"area", &"verb", &"recipe", &"fight", &"boss"]
## Stand-in for the number of times the event happened, inside `reason`.
const COUNT_TOKEN: String = "{count}"

## The unlock id other systems gate content by. It starts with its category, for
## example `room_attic` or `boss_vacuum`.
@export var id: StringName = &""
@export var category: StringName = &"room"
@export var display_name: String = ""
@export_multiline var flavor: String = ""
## Open from the first day. A starting rule has no event and no requirements.
@export var starting: bool = false
## What the party has to do, as the name of a counted event such as `took_item`.
@export var event: StringName = &""
## How many times the event has to happen.
@export_range(1, 100000) var count: int = 1
## Unlock ids that must be open first.
@export var requires: Array[StringName] = []
## The "because" half of "You discovered X because Y". May hold {count}.
@export var reason: String = ""


## The reason as shown to the player, with the number filled in.
func cause_text() -> String:
	return reason.replace(COUNT_TOKEN, str(count))
