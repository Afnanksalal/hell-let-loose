class_name HllEffectRule
extends Resource
## A cause: what the day's tally of one activity turns into at sunset (D130).
##
## A rule fires when the tally of its `activity` is between `min_amount` and `max_amount`
## (`max_amount` below zero means no upper limit; 0 and 0 means "did none of it"), when none
## of its `prevented_by` activities happened that day, and when its seeded `chance` roll
## passes. It then picks one of its outcomes by weight, so the same day does not always give
## the same state. The state picked is never the one this baby got from this rule last time.
## Authored as one Resource per rule in game/data/effects/rules.

const MAX_LEVEL: int = 3

@export var id: StringName = &""
@export var display_name: String = ""
@export var activity: StringName = &""
@export_range(0.0, 50.0) var min_amount: float = 1.0
## Upper limit of the tally, or -1 for none.
@export_range(-1.0, 50.0) var max_amount: float = -1.0
## Chance the rule fires when the tally fits, decided by the seeded roll.
@export_range(0.05, 1.0) var chance: float = 1.0
## Extra tally that adds one level to the state (at least 0.5).
@export_range(0.5, 50.0) var level_step: float = 1.0
## Chance of one surprise level on top of the tally's own.
@export_range(0.0, 1.0) var surprise: float = 0.0
## Activities that, when done the same day, stop the rule (counterplay before the night).
@export var prevented_by: Array[StringName] = []
## The states the rule can give, with a weight each (the arrays line up).
@export var outcome_states: Array[StringName] = []
@export var outcome_weights: Array[int] = []
## Higher goes first when more rules fire than the night has room for.
@export_range(0, 100) var priority: int = 0
## Why it happened, in the player's words. `{amount}` is the day's tally.
@export_multiline var cause_text: String = ""
## Shown before the rule is discovered, so the player knows what to try.
@export_multiline var hint: String = ""


## True when a day's tally of the activity makes this rule fit.
func matches(amount: float) -> bool:
	if amount < min_amount:
		return false
	return max_amount < 0.0 or amount <= max_amount


## The level a tally earns: 1 at the threshold, one more for every `level_step` above it,
## plus one for a surprise, never above the cap.
func level_for(amount: float, surprised: bool) -> int:
	var base: int = 1 + int(floorf((maxf(amount - min_amount, 0.0)) / level_step))
	return clampi(base + (1 if surprised else 0), 1, MAX_LEVEL)


## The cause sentence with the day's tally filled in.
func explain(amount: float) -> String:
	var shown: String = (
		str(int(amount)) if is_equal_approx(amount, roundf(amount)) else "%.1f" % amount
	)
	return cause_text.replace("{amount}", shown)
