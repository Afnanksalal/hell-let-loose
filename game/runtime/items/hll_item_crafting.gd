class_name HllItemCrafting
extends RefCounted
## The crafting table (D144). The player experiments: pick a table verb and up to four
## household things and see what happens. A recipe is a secret until a try matches it.
## A match uses up the ingredients, makes the result and writes the recipe in the book. A
## miss costs nothing, gives a funny line, and after enough different misses in a row the
## table hints at a recipe nearby.
##
## The host runs every try: verb, ingredients, stage, unlocks and inventory are checked
## before anything changes, a refusal changes nothing, and a result that does not fit is
## refused before the ingredients are taken. A craft is deterministic from the campaign
## seed and the section's craft counter. Trying the same combination again gives the same
## answer and never counts toward a hint, so a hint cannot be farmed by repeating one try.

var generator: HllItemGenerator
var catalog: HllItemCatalog
var tables: HllItemTables
var unlocks: HllItemUnlocks
var novelty: HllItemNovelty

var _naming: HllItemNaming


func _init(p_generator: HllItemGenerator) -> void:
	generator = p_generator
	catalog = p_generator.catalog
	tables = p_generator.catalog.tables
	unlocks = p_generator.unlocks
	novelty = p_generator.novelty
	_naming = HllItemNaming.new(tables, novelty)


## One try at the table. `ingredient_ids` may repeat an id to use several of it.
func craft(
	section: HllItemSection, verb: StringName, ingredient_ids: Array[StringName], stage: int
) -> HllItemResult:
	var refusal := _refusal(section, verb, ingredient_ids, stage)
	if refusal != null:
		return refusal
	var recipe := catalog.recipe_for(verb, ingredient_ids)
	if recipe == null or not _ready(recipe, stage):
		return _dud(section, verb, ingredient_ids, stage, recipe != null)
	return _make(section, recipe, ingredient_ids, stage)


## The recipe book: one entry per recipe a character at `stage` could find. A known recipe
## shows its verb, ingredients and result; an unknown one shows only that it exists.
func recipe_book(section: HllItemSection, stage: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for recipe in catalog.recipes():
		if not _ready(recipe, stage):
			continue
		if section.knows_recipe(recipe.id):
			var made := catalog.item_part(recipe.result_kind, recipe.result_id)
			(
				out
				. append(
					{
						"id": recipe.id,
						"known": true,
						"verb": recipe.verb,
						"inputs": Array(recipe.inputs),
						"result_kind": recipe.result_kind,
						"result_id": recipe.result_id,
						"result_name": made.display_name if made != null else "",
					}
				)
			)
		else:
			out.append({"id": recipe.id, "known": false})
	return out


## {"known": int, "available": int} for the book at this stage.
func book_progress(section: HllItemSection, stage: int) -> Dictionary:
	var known := 0
	var available := 0
	for recipe in catalog.recipes():
		if _ready(recipe, stage):
			available += 1
			if section.knows_recipe(recipe.id):
				known += 1
	return {"known": known, "available": available}


# --- checks ------------------------------------------------------------------------


func _refusal(
	section: HllItemSection, verb: StringName, ingredient_ids: Array[StringName], stage: int
) -> HllItemResult:
	if not HllItemStage.is_valid(stage):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "bad stage")
	if not tables.has_verb(verb):
		return HllItemResult.refuse(HllItemResult.Status.UNKNOWN_VERB, "unknown verb")
	var rule := tables.verb(verb)
	if stage < int(rule["min_stage"]) or not unlocks.is_unlocked(rule["unlock"] as StringName):
		return HllItemResult.refuse(HllItemResult.Status.LOCKED, "the table cannot do that yet")
	if (
		ingredient_ids.size() < int(rule["min_inputs"])
		or ingredient_ids.size() > int(rule["max_inputs"])
	):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "wrong number of ingredients")
	return _ingredient_refusal(section, _needs(ingredient_ids), stage)


func _ingredient_refusal(section: HllItemSection, needs: Dictionary, stage: int) -> HllItemResult:
	for id: StringName in needs:
		var ingredient := catalog.part(HllItemContent.KIND_INGREDIENT, id)
		var status := HllItemResult.Status.OK
		var reason := ""
		if ingredient == null:
			status = HllItemResult.Status.UNKNOWN_INGREDIENT
			reason = "unknown ingredient"
		elif not ingredient.available_at(stage) or not unlocks.is_unlocked(ingredient.unlock_id):
			status = HllItemResult.Status.LOCKED
			reason = "that ingredient is not yours yet"
		elif section.ingredient_count(id) < int(needs[id]):
			status = HllItemResult.Status.MISSING
			reason = "not enough of that ingredient"
		if status != HllItemResult.Status.OK:
			return HllItemResult.refuse(status, reason)
	return null


static func _needs(ingredient_ids: Array[StringName]) -> Dictionary:
	var needs: Dictionary = {}
	for id in ingredient_ids:
		needs[id] = int(needs.get(id, 0)) + 1
	return needs


## True when the recipe's own stage range and unlock allow it and so do its result's.
func _ready(recipe: HllRecipe, stage: int) -> bool:
	if not recipe.available_at(stage) or not unlocks.is_unlocked(recipe.unlock_id):
		return false
	var result := catalog.item_part(recipe.result_kind, recipe.result_id)
	if (
		result == null
		or not result.available_at(stage)
		or not unlocks.is_unlocked(result.unlock_id)
	):
		return false
	return stage >= int(tables.verb(recipe.verb).get("min_stage", 0))


# --- outcomes ----------------------------------------------------------------------


func _make(
	section: HllItemSection, recipe: HllRecipe, ingredient_ids: Array[StringName], stage: int
) -> HllItemResult:
	var needs := _needs(ingredient_ids)
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.CRAFTED
	result.recipe_id = recipe.id
	var made: HllGeneratedItem = null
	if recipe.result_kind == &"ingredient":
		var held := section.ingredient_count(recipe.result_id)
		var after_use := held - int(needs.get(recipe.result_id, 0))
		if after_use >= tables.limit("max_stack"):
			return HllItemResult.refuse(HllItemResult.Status.FULL, "no room for more of that")
	else:
		if not section.can_add_item():
			return HllItemResult.refuse(HllItemResult.Status.FULL, "the toy chest is full")
		made = _build(section, recipe, ingredient_ids, stage)
		if made == null:
			return _dud(section, recipe.verb, ingredient_ids, stage, true)
	if made != null and not section.add_item(made):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "the result cannot be stored")
	section.take_ingredients(needs)
	if made != null:
		result.items.append(made)
		result.text = "You made %s. %s" % [made.display_name, made.flavor]
	else:
		section.add_ingredient(recipe.result_id, 1)
		result.ingredients[recipe.result_id] = 1
		var part := catalog.part(HllItemContent.KIND_INGREDIENT, recipe.result_id)
		result.text = "You made %s. %s" % [part.display_name, part.flavor]
	result.new_recipe = section.learn_recipe(recipe.id)
	section.crafts += 1
	section.dud_streak = 0
	var key := HllRecipe.make_key(recipe.verb, ingredient_ids)
	_remember_try(section, key)
	return result


func _build(
	section: HllItemSection, recipe: HllRecipe, ingredient_ids: Array[StringName], stage: int
) -> HllGeneratedItem:
	var spec := HllItemSpec.make(
		recipe.result_kind, stage, section.generation, "craft:%s" % recipe.id
	)
	spec.forced_base = recipe.result_id
	spec.min_rarity = 1
	for id in ingredient_ids:
		spec.tags.append_array(catalog.part(HllItemContent.KIND_INGREDIENT, id).tags)
	var seed_value := HllItemSeed.derive(section.seed_value, "craft:%d" % section.crafts)
	return generator.generate(seed_value, spec, section.taken_names())


func _dud(
	section: HllItemSection,
	verb: StringName,
	ingredient_ids: Array[StringName],
	stage: int,
	locked: bool
) -> HllItemResult:
	var key := HllRecipe.make_key(verb, ingredient_ids)
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.DUD
	var again := section.tried.has(key)
	var seed_value := HllItemSeed.derive(section.seed_value, "dud:%s" % key)
	var rng := HllBattleRng.from_seed(seed_value)
	if again:
		var neutral := HllItemNaming.new(tables, HllItemNovelty.new())
		result.text = neutral.build_dud(rng, locked)
		return result
	result.text = _naming.build_dud(rng, locked)
	_remember_try(section, key)
	section.dud_streak += 1
	if section.dud_streak >= tables.hint_after():
		result.hint = _hint(section, verb, ingredient_ids, stage, rng)
		if not result.hint.is_empty():
			section.dud_streak = 0
	return result


func _remember_try(section: HllItemSection, key: String) -> void:
	if section.tried.has(key):
		section.tried[key] = int(section.tried[key]) + 1
	elif section.tried.size() < tables.limit("max_tried"):
		section.tried[key] = 1


## A hint toward a recipe the table could make now and the player has not found: the one
## that shares the most ingredients with the failed try, lowest id first.
func _hint(
	section: HllItemSection,
	verb: StringName,
	ingredient_ids: Array[StringName],
	stage: int,
	rng: HllBattleRng
) -> String:
	var best: HllRecipe = null
	var best_overlap := -1
	for recipe in catalog.recipes():
		if recipe.verb != verb or section.knows_recipe(recipe.id) or not _ready(recipe, stage):
			continue
		if not _inputs_open(recipe, stage):
			continue
		var overlap := 0
		for input in recipe.inputs:
			if ingredient_ids.has(StringName(input)):
				overlap += 1
		if overlap > best_overlap:
			best = recipe
			best_overlap = overlap
	if best == null:
		return ""
	var first := catalog.part(HllItemContent.KIND_INGREDIENT, StringName(best.inputs[0]))
	var last := catalog.part(
		HllItemContent.KIND_INGREDIENT, StringName(best.inputs[best.inputs.size() - 1])
	)
	return _naming.build_hint(rng, verb, _word_of(first), _word_of(last))


func _inputs_open(recipe: HllRecipe, stage: int) -> bool:
	for input in recipe.inputs:
		var ingredient := catalog.part(HllItemContent.KIND_INGREDIENT, StringName(input))
		if (
			ingredient == null
			or not ingredient.available_at(stage)
			or not unlocks.is_unlocked(ingredient.unlock_id)
		):
			return false
	return true


static func _word_of(ingredient: HllItemPart) -> String:
	return (
		ingredient.tags[0] if not ingredient.tags.is_empty() else ingredient.display_name.to_lower()
	)
