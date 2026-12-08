class_name HllEffectActivity
extends Resource
## One thing a baby can do during the day that the effects system counts (D130).
##
## An activity either comes from a household verb (`verb`, optionally narrowed to one item
## kind) or is recorded by id by another system (`verb` left empty), for example a scene
## that serves mashed peas. The amount counts toward the day's tally, which the rules read
## when the day ends. Authored as one Resource per activity in game/data/effects/activities.

## Pseudo verb the household uses when a baby cries; it is not a client request.
const VERB_CRY: StringName = &"cry"

@export var id: StringName = &""
@export var display_name: String = ""
## Household verb that records this activity, or empty when another system records it.
@export var verb: StringName = &""
## Item kind the verb must involve (`cookie`, `toy`), or empty for any.
@export var item_kind: StringName = &""
## What one occurrence adds to the day's tally.
@export_range(0.1, 20.0) var amount: float = 1.0
## The most the tally of this activity can reach in one day, so a save cannot grow.
@export_range(1.0, 50.0) var daily_cap: float = 12.0
## Tells the player how to do it (shown with the rules that read it).
@export_multiline var hint: String = ""


## True when the household verb (with the item kind it involved) counts as this activity.
func matches_verb(p_verb: StringName, p_item_kind: StringName) -> bool:
	if verb == &"" or verb != p_verb:
		return false
	return item_kind == &"" or item_kind == p_item_kind
