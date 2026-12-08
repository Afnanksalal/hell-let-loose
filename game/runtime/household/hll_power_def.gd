class_name HllPowerDef
extends Resource
## One daytime behavior that earns a nighttime power. Authored as a sub-resource of
## the household tuning (game/data/household/household_tuning.tres). Every number
## here is a prototype value, not a balance commitment (D054).

## What happens when the same behavior is repeated while the power is active.
enum Stacking { REFRESH, EXTEND, IGNORE }

@export var id: StringName = &""
@export var display_name: String = ""
## The behavior event that earns the power, for example &"ate_cookie".
@export var behavior: StringName = &""
## Shown before the power is discovered, so the player can guess what to try.
@export var hint: String = ""
## Shown once discovered: what the baby does differently at night.
@export var effect_text: String = ""
## The comic price of the power, always readable next to the benefit.
@export var cost_text: String = ""
## Nights the power lasts. A night counts when the night phase is played.
@export_range(1, 9) var duration_nights: int = 1
@export var stacking: Stacking = Stacking.REFRESH
## Longest the power can last after stacking, in nights.
@export_range(1, 9) var max_nights: int = 1
## Battle effect: added to the baby's maximum hp (may be negative).
@export var hp_delta: int = 0
## Battle effect: moves added to the baby's list for the night.
@export var grant_moves: Array[StringName] = []
## Household events that end the power early, for example &"caught_sunset".
@export var reset_on: Array[StringName] = []
