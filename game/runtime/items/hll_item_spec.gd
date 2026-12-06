class_name HllItemSpec
extends RefCounted
## What the generator is asked to make: the kind, the age stage and the generation it is
## made for, where it came from and, for crafting, which base it must use and which tags
## the ingredients lend it.

var kind: StringName = &"gear"
var stage: int = 0
var generation: int = 1
var origin: String = "crate:0"
## A base id the item must use, or empty to pick one.
var forced_base: StringName = &""
## No rarity below this rank is rolled, unless nothing at or above it fits the stage.
var min_rarity: int = 0
## Tags that make matching affixes more likely, for example the tags of the ingredients.
var tags: PackedStringArray = PackedStringArray()


static func make(
	p_kind: StringName, p_stage: int, p_generation: int, p_origin: String
) -> HllItemSpec:
	var spec := HllItemSpec.new()
	spec.kind = p_kind
	spec.stage = p_stage
	spec.generation = p_generation
	spec.origin = p_origin
	return spec
