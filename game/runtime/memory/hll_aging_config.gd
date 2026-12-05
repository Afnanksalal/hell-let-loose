class_name HllAgingConfig
extends Resource
## Tunable numbers for memory aging (D016). Stored as game/data/aging/default_aging.tres.

## Share of the missing strength a single use adds. Gains shrink as strength nears 1.0.
@export_range(0.0, 1.0) var gain_base: float = 0.3
## Strength lost on an unused day for a newborn memory with zero strength resistance.
@export_range(0.0, 0.5) var fade_base: float = 0.04
## Extra fade multiplier per day of age: fade scales by 1 + age_days * this.
@export_range(0.0, 1.0) var age_fade_per_day: float = 0.05
## How much a strong memory slows its own fade. 0 = none, 0.9 = nearly stops.
@export_range(0.0, 0.95) var strength_resist: float = 0.7
## At or below this strength a memory counts as forgotten and drops to 0.
@export_range(0.0, 0.2) var forget_below: float = 0.02
## Strength given to a memory when it is first learned.
@export_range(0.0, 1.0) var start_strength: float = 0.5
