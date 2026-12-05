class_name HllItemGrants
extends RefCounted
## Turns campaign progress into items (D145, D148): the drops a paid reward brings and the
## mystery crate bought with toy parts. Both are idempotent and deterministic.
##
## A drop is keyed by the reward id HllCampaignProgress already pays once. This class
## writes `reward:<id>` in the section's claims, so a reward replayed after a dropped
## message, a reconnect or a reload drops nothing a second time. What drops comes from the
## campaign seed and the reward id alone.
##
## A crate is paid for from the shared toy parts. Nothing is spent unless the item is made
## and stored, and a refusal leaves the balance and the section as they were.

const REWARD_PREFIX: String = "reward:"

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


## Turns one paid reward into ingredients and maybe an item. `reward` is the answer of
## HllCampaignProgress.award; a refused or repeated reward drops nothing.
func on_reward(
	section: HllItemSection, reward: HllProgressResult, outcome: StringName, stage: int
) -> HllItemResult:
	var refusal := _reward_refusal(section, reward, outcome, stage)
	if refusal != null:
		return refusal
	var claim_id := REWARD_PREFIX + reward.reward_id
	var drop := tables.drop_for(outcome)
	var rng := HllBattleRng.from_seed(HllItemSeed.derive(section.seed_value, reward.reward_id))
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.GRANTED
	_drop_ingredients(section, rng, stage, int(drop["ingredients"]), result)
	if rng.range_int(1, 100) <= int(drop["item_pct"]):
		_drop_item(section, rng, stage, reward.reward_id, result)
	section.claim(claim_id)
	return result


## Buys a mystery crate with the shared toy parts and opens it. The price is in the rule
## table; nothing is spent when the toy chest is full or nothing could be made.
func open_crate(
	section: HllItemSection, progress: HllCampaignProgress, stage: int
) -> HllItemResult:
	if not HllItemStage.is_valid(stage):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "bad stage")
	var cost := tables.crate_cost()
	for resource: StringName in cost:
		if not progress.balances.has(resource) or progress.balance(resource) < int(cost[resource]):
			return HllItemResult.refuse(
				HllItemResult.Status.INSUFFICIENT, "not enough %s" % resource
			)
	if not section.can_add_item():
		return HllItemResult.refuse(HllItemResult.Status.FULL, "the toy chest is full")
	var number := section.serial + 1
	var rng := HllBattleRng.from_seed(
		HllItemSeed.derive(section.seed_value, "crate:%d:%d" % [section.generation, number])
	)
	var spec := HllItemSpec.make(_crate_kind(rng), stage, section.generation, "crate:%d" % number)
	var made := generator.generate(rng.next_u32(), spec, section.taken_names())
	if made == null or not section.add_item(made):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "the crate was empty")
	for resource: StringName in cost:
		progress.balances[resource] = progress.balance(resource) - int(cost[resource])
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.GRANTED
	result.items.append(made)
	result.text = "%s: %s. %s" % [_naming.crate_name(rng), made.display_name, made.flavor]
	return result


# --- internals ---------------------------------------------------------------------


func _reward_refusal(
	section: HllItemSection, reward: HllProgressResult, outcome: StringName, stage: int
) -> HllItemResult:
	if reward == null or not HllProgressData.is_reward_id(reward.reward_id):
		return HllItemResult.refuse(HllItemResult.Status.INVALID, "no reward to turn into drops")
	if (
		reward.duplicate
		or reward.status == HllProgressResult.Status.DUPLICATE
		or section.has_claimed(REWARD_PREFIX + reward.reward_id)
	):
		var again := HllItemResult.refuse(HllItemResult.Status.DUPLICATE, "already dropped")
		again.duplicate = true
		return again
	var problem := ""
	var status := HllItemResult.Status.INVALID
	if not reward.ok():
		problem = "that reward was not paid"
	elif not HllItemStage.is_valid(stage):
		problem = "bad stage"
	elif tables.drop_for(outcome).is_empty():
		problem = "that outcome drops nothing"
	elif section.claims_full():
		problem = "too many drops remembered"
		status = HllItemResult.Status.FULL
	return null if problem.is_empty() else HllItemResult.refuse(status, problem)


func _drop_ingredients(
	section: HllItemSection, rng: HllBattleRng, stage: int, count: int, result: HllItemResult
) -> void:
	var pool: Array[HllIngredient] = []
	for entry in catalog.eligible(HllItemContent.KIND_INGREDIENT, stage, unlocks):
		if not (entry as HllIngredient).craft_only:
			pool.append(entry as HllIngredient)
	if pool.is_empty():
		return
	for _i in count:
		var weights: Array[float] = []
		for candidate in pool:
			var fresh := 0.1 + 0.9 * novelty.score(&"ingredient", String(candidate.id))
			weights.append(float(candidate.weight) * fresh)
		var picked := pool[HllItemSeed.pick(rng, weights)]
		novelty.mark(&"ingredient", String(picked.id))
		if section.add_ingredient(picked.id, 1) > 0:
			result.ingredients[picked.id] = int(result.ingredients.get(picked.id, 0)) + 1


func _drop_item(
	section: HllItemSection, rng: HllBattleRng, stage: int, reward_id: String, result: HllItemResult
) -> void:
	var spec := HllItemSpec.make(_crate_kind(rng), stage, section.generation, reward_id)
	var made := generator.generate(rng.next_u32(), spec, section.taken_names())
	if made == null:
		return
	if section.add_item(made):
		result.items.append(made)
	else:
		result.overflow += 1


func _crate_kind(rng: HllBattleRng) -> StringName:
	var kinds := tables.crate_kinds()
	var ids: Array[StringName] = []
	for kind: StringName in kinds:
		ids.append(kind)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var weights: Array[float] = []
	for kind in ids:
		weights.append(float(kinds[kind]))
	return ids[HllItemSeed.pick(rng, weights)]
