class_name HllEffectState
extends Resource
## A body state a baby carries into the night (D131): what it does, what it costs, how long
## it lasts, how to get rid of it and what its owner says when it arrives.
##
## A combo state has `fuses` (two other states). It is never given by a rule: it exists while
## the baby holds both parts, and while it exists its skills replace the parts' skills.
## Authored as one Resource per state in game/data/effects/states.

enum Stacking { INTENSIFY, REFRESH, EXTEND, IGNORE }

const MAX_LEVEL: int = 3
const MAX_NIGHTS: int = 5

@export var id: StringName = &""
@export var display_name: String = ""
@export var icon_text: String = ""
## Groups states for the screen: gut, energy, mess, mood or helper.
@export var category: StringName = &"gut"
@export_range(1, 3) var max_level: int = 3
@export_range(1, 3) var duration_nights: int = 1
@export_range(1, 5) var max_nights: int = 2
## What repeating the cause does while the state is held: INTENSIFY adds a level and
## restarts the clock, REFRESH restarts the clock, EXTEND adds nights up to `max_nights`,
## IGNORE leaves the state alone.
@export var stacking: Stacking = Stacking.INTENSIFY
@export_group("Battle")
## Added to the baby's maximum hp for every level (may be negative).
@export var hp_per_level: int = 0
## Moves the state lends, by tier: the first at level 1, the second at level 2 and so on.
## The tier the level earns is the one lent, and only one move per state.
@export var skills: Array[StringName] = []
@export_range(1, 3) var skill_min_level: int = 1
@export_group("Household")
## Change to how loud the baby is, per level (0.2 is 20 percent louder).
@export_range(-0.5, 1.0) var noise_per_level: float = 0.0
## Change to how much a parent's worry grows from the baby's mischief, per level.
@export_range(-0.5, 1.0) var suspicion_per_level: float = 0.0
## Change to how readily the baby cries, per level.
@export_range(-0.5, 1.0) var cry_per_level: float = 0.0
## Extra need drain per minute, per level (negative slows it).
@export_range(-0.3, 0.3) var hunger_drain: float = 0.0
@export_range(-0.3, 0.3) var rest_drain: float = 0.0
@export_range(-0.3, 0.3) var comfort_drain: float = 0.0
@export_group("Counterplay")
## Activities that get rid of the state (or ease it, see `cure_nights`).
@export var cures: Array[StringName] = []
## Nights a cure removes. Zero means the whole state goes at once.
@export_range(0, 5) var cure_nights: int = 0
## Household events that end the state at once (`caught_sunset`, `detected_return`).
@export var reset_on: Array[StringName] = []
@export_group("Combo")
@export var fuses: Array[StringName] = []
@export_group("Text")
@export_multiline var effect_text: String = ""
@export_multiline var cost_text: String = ""
@export_multiline var counter_text: String = ""
@export_multiline var flavor: String = ""
## What the narrator says when the state arrives. `{baby}` is the baby's name. Several
## lines, so a second night with the same state reads differently.
@export var gain_lines: Array[String] = []


func is_combo() -> bool:
	return not fuses.is_empty()


## Extra need drain per minute for one level, by need id (`hunger`, `rest`, `comfort`).
func drain_of(need: StringName) -> float:
	match need:
		&"hunger":
			return hunger_drain
		&"rest":
			return rest_drain
		&"comfort":
			return comfort_drain
	return 0.0
