class_name HllRarity
extends HllItemPart
## A rarity tier. `weight` is its chance among the tiers a stage allows; `min_stage` keeps
## the top tiers out of a baby's reach.

@export_range(0, 4) var rank: int = 0
@export_range(0, 4) var affix_min: int = 0
@export_range(0, 4) var affix_max: int = 0
## Power scale in percent: 100 leaves the base power as it is.
@export_range(50, 400) var power_pct: int = 100
@export var color: String = "ffffff"
