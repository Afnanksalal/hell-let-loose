class_name HllItemContent
extends RefCounted
## The item parts as authored content: which registry kinds exist, where their files live,
## what they refer to and which of their texts are localized (D140). HllContent calls
## `declare_into` and `scan_into` so the parts load with the rest of the game's content,
## and `extra_texts` for the strings the rule tables hold.

const KIND_GEAR: StringName = &"item_gear"
const KIND_SKILL: StringName = &"item_skill"
const KIND_COSMETIC: StringName = &"item_cosmetic"
const KIND_AFFIX: StringName = &"item_affix"
const KIND_RARITY: StringName = &"item_rarity"
const KIND_INGREDIENT: StringName = &"item_ingredient"
const KIND_RECIPE: StringName = &"item_recipe"

const ROOT: String = "res://game/data/items"

## Registry kind -> [script class, folder].
const KINDS: Dictionary = {
	&"item_gear": [&"HllGearBase", "res://game/data/items/gear"],
	&"item_skill": [&"HllSkillDef", "res://game/data/items/skills"],
	&"item_cosmetic": [&"HllCosmeticDef", "res://game/data/items/cosmetics"],
	&"item_affix": [&"HllAffix", "res://game/data/items/affixes"],
	&"item_rarity": [&"HllRarity", "res://game/data/items/rarities"],
	&"item_ingredient": [&"HllIngredient", "res://game/data/items/ingredients"],
	&"item_recipe": [&"HllRecipe", "res://game/data/items/recipes"],
}


## Declares the item kinds in a registry.
static func declare_into(registry: HllRegistry) -> void:
	for kind: StringName in KINDS:
		registry.declare(kind, KINDS[kind][0] as StringName, _refs, _texts)


## Reads every item part file into a registry that declared the kinds.
static func scan_into(registry: HllRegistry) -> void:
	for kind: StringName in KINDS:
		registry.scan_dir(kind, KINDS[kind][1] as String)


## A registry of the item parts alone.
static func load_registry() -> HllRegistry:
	var registry := HllRegistry.new()
	declare_into(registry)
	scan_into(registry)
	return registry


## The strings the rule tables hold: key -> source text.
static func extra_texts() -> Dictionary:
	return HllItemTables.shared().texts()


static func _texts(resource: Resource) -> Dictionary:
	var part := resource as HllItemPart
	return {"name": part.display_name, "flavor": part.flavor}


static func _refs(resource: Resource) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var recipe := resource as HllRecipe
	if recipe == null:
		return out
	for input in recipe.inputs:
		out.append({"kind": KIND_INGREDIENT, "id": StringName(input), "field": "inputs"})
	var target := _kind_for_result(recipe.result_kind)
	out.append({"kind": target, "id": recipe.result_id, "field": "result_id"})
	return out


static func _kind_for_result(result_kind: StringName) -> StringName:
	match result_kind:
		&"gear":
			return KIND_GEAR
		&"skill":
			return KIND_SKILL
		&"cosmetic":
			return KIND_COSMETIC
	return KIND_INGREDIENT
