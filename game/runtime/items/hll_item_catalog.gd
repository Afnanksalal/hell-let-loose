class_name HllItemCatalog
extends RefCounted
## Read-only index of every item part, built from an HllRegistry (D140). It answers which
## parts a character may find at a stage and with the unlocks granted so far, finds a
## recipe by its verb and ingredients, and checks that the whole catalogue hangs together:
## references resolve, every stage has content of every kind, and every recipe can be made.
## `problems` lists everything wrong; a catalogue with problems is never used by the game.

const MIN_GEAR: int = 40
const MIN_SKILLS: int = 40
const MIN_COSMETICS: int = 60
const MIN_PER_STAGE: int = 4

static var _shared: HllItemCatalog = null

var problems: Array[String] = []
var tables: HllItemTables

var _parts: Dictionary = {}
var _recipes_by_key: Dictionary = {}
var _rarities: Array[HllRarity] = []


## Builds the catalogue of a registry. Registry problems are reported too.
static func from_registry(registry: HllRegistry, p_tables: HllItemTables = null) -> HllItemCatalog:
	var catalog := HllItemCatalog.new()
	catalog.tables = p_tables if p_tables != null else HllItemTables.shared()
	catalog._index(registry)
	catalog._check()
	return catalog


static func load_default() -> HllItemCatalog:
	return from_registry(HllItemContent.load_registry())


## The shipped catalogue, built once.
static func shared() -> HllItemCatalog:
	if _shared == null:
		_shared = load_default()
	return _shared


func is_valid() -> bool:
	return problems.is_empty()


# --- reads -------------------------------------------------------------------------


## The kinds the generator can build items of.
static func item_kinds() -> Array[StringName]:
	return HllItemTables.KINDS


func kind_for(item_kind: StringName) -> StringName:
	match item_kind:
		&"gear":
			return HllItemContent.KIND_GEAR
		&"skill":
			return HllItemContent.KIND_SKILL
		&"cosmetic":
			return HllItemContent.KIND_COSMETIC
		&"ingredient":
			return HllItemContent.KIND_INGREDIENT
	return &""


func part(registry_kind: StringName, id: StringName) -> HllItemPart:
	return (_parts.get(registry_kind, {}) as Dictionary).get(id) as HllItemPart


## The part of an item kind (gear, skill, cosmetic, ingredient) by id, or null.
func item_part(item_kind: StringName, id: StringName) -> HllItemPart:
	return part(kind_for(item_kind), id)


func has_part(registry_kind: StringName, id: StringName) -> bool:
	return part(registry_kind, id) != null


## Every part of a registry kind, sorted by id.
func parts_of(registry_kind: StringName) -> Array[HllItemPart]:
	var out: Array[HllItemPart] = []
	var table: Dictionary = _parts.get(registry_kind, {})
	var ids: Array = table.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for id: StringName in ids:
		out.append(table[id] as HllItemPart)
	return out


func count_of(registry_kind: StringName) -> int:
	return (_parts.get(registry_kind, {}) as Dictionary).size()


## The parts of a registry kind a character at `stage` can find with these unlocks.
func eligible(registry_kind: StringName, stage: int, unlocks: HllUnlocks) -> Array[HllItemPart]:
	var out: Array[HllItemPart] = []
	for candidate in parts_of(registry_kind):
		if candidate.available_at(stage) and unlocks.is_unlocked(candidate.unlock_id):
			out.append(candidate)
	return out


## Rarities sorted from the most common rank to the rarest.
func rarities() -> Array[HllRarity]:
	return _rarities.duplicate()


func rarity(id: StringName) -> HllRarity:
	return part(HllItemContent.KIND_RARITY, id) as HllRarity


## The recipe for a verb and ingredient ids (any order), or null.
func recipe_for(verb: StringName, ingredient_ids: Array) -> HllRecipe:
	return _recipes_by_key.get(HllRecipe.make_key(verb, ingredient_ids)) as HllRecipe


func recipes() -> Array[HllRecipe]:
	var out: Array[HllRecipe] = []
	for entry in parts_of(HllItemContent.KIND_RECIPE):
		out.append(entry as HllRecipe)
	return out


## Cosmetic id -> sticker cost for every cosmetic the shop sells.
func shop_cosmetics() -> Dictionary:
	var out: Dictionary = {}
	for entry in parts_of(HllItemContent.KIND_COSMETIC):
		var cosmetic := entry as HllCosmeticDef
		if cosmetic.shop_cost > 0:
			out[cosmetic.id] = cosmetic.shop_cost
	return out


## Every unlock id any part or verb asks for, sorted. The unlock owner (HllUnlocks) can
## grant exactly these.
func unlock_ids() -> Array[StringName]:
	var seen: Dictionary = {}
	for registry_kind: StringName in _parts:
		for id: StringName in _parts[registry_kind]:
			var unlock_id := (_parts[registry_kind][id] as HllItemPart).unlock_id
			if unlock_id != &"":
				seen[unlock_id] = true
	for verb in tables.verb_ids():
		var unlock_id: StringName = tables.verb(verb)["unlock"]
		if unlock_id != &"":
			seen[unlock_id] = true
	var out: Array[StringName] = []
	for id: StringName in seen:
		out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


# --- loading and checks ------------------------------------------------------------


func _index(registry: HllRegistry) -> void:
	problems.append_array(registry.validate())
	for registry_kind: StringName in HllItemContent.KINDS:
		var table: Dictionary = {}
		for id in registry.ids(registry_kind):
			table[id] = registry.get_resource(registry_kind, id)
		_parts[registry_kind] = table
	for entry in parts_of(HllItemContent.KIND_RARITY):
		_rarities.append(entry as HllRarity)
	_rarities.sort_custom(func(a: HllRarity, b: HllRarity) -> bool: return a.rank < b.rank)
	for recipe in recipes():
		var key := recipe.key()
		if _recipes_by_key.has(key):
			problems.append(
				(
					"recipes %s and %s use the same verb and ingredients"
					% [_recipes_by_key[key].id, recipe.id]
				)
			)
		else:
			_recipes_by_key[key] = recipe


func _check() -> void:
	if not tables.is_valid():
		problems.append_array(tables.problems)
	_check_sizes()
	_check_parts()
	_check_rarities()
	_check_affixes()
	_check_recipes()
	_check_stage_coverage()
	problems.sort()


func _check_sizes() -> void:
	_require_count(HllItemContent.KIND_GEAR, MIN_GEAR, "gear bases")
	_require_count(HllItemContent.KIND_SKILL, MIN_SKILLS, "skills")
	_require_count(HllItemContent.KIND_COSMETIC, MIN_COSMETICS, "cosmetics")
	_require_count(HllItemContent.KIND_AFFIX, 20, "affixes")
	_require_count(HllItemContent.KIND_INGREDIENT, 20, "ingredients")
	_require_count(HllItemContent.KIND_RECIPE, 20, "recipes")


func _require_count(registry_kind: StringName, minimum: int, label: String) -> void:
	if count_of(registry_kind) < minimum:
		problems.append("the catalogue needs at least %d %s" % [minimum, label])


func _check_parts() -> void:
	for registry_kind: StringName in _parts:
		for entry in parts_of(registry_kind):
			var label := "%s %s" % [registry_kind, entry.id]
			if entry.display_name.strip_edges().is_empty():
				problems.append("%s: needs a name" % label)
			if entry.flavor.strip_edges().is_empty():
				problems.append("%s: needs flavour text" % label)
			if (
				not HllItemStage.is_valid(entry.min_stage)
				or not HllItemStage.is_valid(entry.max_stage)
			):
				problems.append("%s: stages must be 0 to 4" % label)
			elif entry.min_stage > entry.max_stage:
				problems.append("%s: min_stage is above max_stage" % label)
			if entry.weight < 1 or entry.weight > 100:
				problems.append("%s: weight must be 1 to 100" % label)
	_check_slots()


func _check_slots() -> void:
	for entry in parts_of(HllItemContent.KIND_GEAR):
		var gear := entry as HllGearBase
		if not HllGearBase.SLOTS.has(gear.slot) or gear.base_power < 1:
			problems.append("gear %s: bad slot or power" % gear.id)
	for entry in parts_of(HllItemContent.KIND_SKILL):
		var skill := entry as HllSkillDef
		if not HllSkillDef.SCOPES.has(skill.scope) or skill.base_power < 1:
			problems.append("skill %s: bad scope or power" % skill.id)
	for entry in parts_of(HllItemContent.KIND_COSMETIC):
		var cosmetic := entry as HllCosmeticDef
		if not HllCosmeticDef.SLOTS.has(cosmetic.slot) or cosmetic.shop_cost > 99:
			problems.append("cosmetic %s: bad slot or price" % cosmetic.id)


func _check_rarities() -> void:
	if _rarities.size() < 3:
		problems.append("the catalogue needs at least 3 rarity tiers")
	for i in _rarities.size():
		var tier := _rarities[i]
		if tier.rank != i:
			problems.append("rarity %s: ranks must run 0, 1, 2 without gaps" % tier.id)
		if tier.affix_min > tier.affix_max or tier.affix_max > 4:
			problems.append("rarity %s: affix counts must be ordered and at most 4" % tier.id)
		if i > 0 and tier.affix_max < _rarities[i - 1].affix_max:
			problems.append("rarity %s: affix count must not fall as rarity rises" % tier.id)
		if tier.color.length() != 6 or not tier.color.is_valid_hex_number():
			problems.append("rarity %s: color must be six hex digits" % tier.id)
	if not _rarities.is_empty() and _rarities[0].min_stage != 0:
		problems.append("the most common rarity must be available at stage 0")


func _check_affixes() -> void:
	for entry in parts_of(HllItemContent.KIND_AFFIX):
		var affix := entry as HllAffix
		if affix.position != HllAffix.PREFIX and affix.position != HllAffix.SUFFIX:
			problems.append("affix %s: position must be prefix or suffix" % affix.id)
		if affix.applies_to.is_empty():
			problems.append("affix %s: must apply to something" % affix.id)
		for item_kind in affix.applies_to:
			if not HllAffix.KINDS.has(StringName(item_kind)):
				problems.append("affix %s: unknown kind %s" % [affix.id, item_kind])
		if affix.group == &"":
			problems.append("affix %s: needs a conflict group" % affix.id)
	for item_kind in HllAffix.KINDS:
		for position in [HllAffix.PREFIX, HllAffix.SUFFIX]:
			if _affixes_for(item_kind, position as StringName, 0).is_empty():
				problems.append(
					"no %s %s can roll on the most common rarity" % [position, item_kind]
				)


func _affixes_for(item_kind: StringName, position: StringName, rank: int) -> Array[HllAffix]:
	var out: Array[HllAffix] = []
	for entry in parts_of(HllItemContent.KIND_AFFIX):
		var affix := entry as HllAffix
		if (
			affix.position == position
			and affix.applies_to.has(String(item_kind))
			and affix.min_rarity <= rank
		):
			out.append(affix)
	return out


func _check_recipes() -> void:
	for recipe in recipes():
		var label := "recipe %s" % recipe.id
		if not tables.has_verb(recipe.verb):
			problems.append("%s: unknown verb %s" % [label, recipe.verb])
			continue
		var verb := tables.verb(recipe.verb)
		if (
			recipe.inputs.size() < int(verb["min_inputs"])
			or recipe.inputs.size() > int(verb["max_inputs"])
		):
			problems.append(
				(
					"%s: %s takes %d to %d ingredients"
					% [label, recipe.verb, verb["min_inputs"], verb["max_inputs"]]
				)
			)
		if not HllRecipe.RESULT_KINDS.has(recipe.result_kind):
			problems.append("%s: unknown result kind %s" % [label, recipe.result_kind])
			continue
		_check_recipe_stages(recipe, verb)


## A recipe must be makeable: some stage in its own range has the verb, every ingredient
## and the result all available.
func _check_recipe_stages(recipe: HllRecipe, verb: Dictionary) -> void:
	var result := item_part(recipe.result_kind, recipe.result_id)
	var low: int = maxi(recipe.min_stage, int(verb["min_stage"]))
	var high: int = recipe.max_stage
	if result != null:
		low = maxi(low, result.min_stage)
		high = mini(high, result.max_stage)
	for input in recipe.inputs:
		var ingredient := part(HllItemContent.KIND_INGREDIENT, StringName(input))
		if ingredient != null:
			low = maxi(low, ingredient.min_stage)
			high = mini(high, ingredient.max_stage)
	if low > high:
		problems.append(
			"recipe %s: no age stage has the verb, every ingredient and the result" % recipe.id
		)
	if recipe.result_kind == &"ingredient":
		var made := part(HllItemContent.KIND_INGREDIENT, recipe.result_id) as HllIngredient
		if made != null and not made.craft_only:
			problems.append("recipe %s: makes an ingredient that can also be found" % recipe.id)


func _check_stage_coverage() -> void:
	for stage in HllItemStage.COUNT:
		for registry_kind: StringName in [
			HllItemContent.KIND_GEAR, HllItemContent.KIND_SKILL, HllItemContent.KIND_COSMETIC
		]:
			var open := 0
			for entry in parts_of(registry_kind):
				if entry.available_at(stage) and entry.unlock_id == &"":
					open += 1
			if open < MIN_PER_STAGE:
				problems.append(
					(
						"%s: stage %s has fewer than %d ungated parts"
						% [registry_kind, HllItemStage.id_of(stage), MIN_PER_STAGE]
					)
				)
		var found := 0
		for entry in parts_of(HllItemContent.KIND_INGREDIENT):
			var ingredient := entry as HllIngredient
			if (
				not ingredient.craft_only
				and ingredient.available_at(stage)
				and ingredient.unlock_id == &""
			):
				found += 1
		if found < MIN_PER_STAGE:
			problems.append(
				(
					"stage %s has fewer than %d ingredients that can be found"
					% [HllItemStage.id_of(stage), MIN_PER_STAGE]
				)
			)


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
