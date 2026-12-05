class_name HllItemGenerator
extends RefCounted
## The seeded item generator (D141, D142). It combines a base part, a rarity and affixes
## into one named item with generated flavour text. Everything is deterministic: the same
## seed, spec, catalogue, unlock state and novelty history always give the same item, and
## nothing reads the clock or the global random generator.
##
## The pool is built from parts, not listed: with 40 gear bases, 55 affixes, five rarities
## and the name grammar there are far more distinct items than any campaign will see. The
## novelty history steers each pick toward parts the save has not met yet, and the name is
## never one the save already holds.

const MAX_PREFIXES: int = 2
const MAX_SUFFIXES: int = 2
const TAG_BONUS: float = 1.0
## How strongly a stale part is held back: a part seen often keeps at least this share of
## its weight, so it can still be rolled when nothing fresher fits.
const STALE_FLOOR: float = 0.1

var catalog: HllItemCatalog
var unlocks: HllItemUnlocks
var novelty: HllItemNovelty

var _naming: HllItemNaming


func _init(p_catalog: HllItemCatalog, p_unlocks: HllItemUnlocks, p_novelty: HllItemNovelty) -> void:
	catalog = p_catalog
	unlocks = p_unlocks
	novelty = p_novelty
	_naming = HllItemNaming.new(p_catalog.tables, p_novelty)


## Builds one item, or null when nothing fits the spec: an unknown kind, a forced base
## that is locked or outside the stage, or no part for the stage. `taken_names` holds the
## lower-case names the save already has; the new name is not among them. The caller
## gives the item its uid and records its name.
func generate(seed_value: int, spec: HllItemSpec, taken_names: Dictionary) -> HllGeneratedItem:
	if not HllItemCatalog.item_kinds().has(spec.kind) or not HllItemStage.is_valid(spec.stage):
		return null
	var rng := HllBattleRng.from_seed(seed_value)
	var base := _pick_base(rng, spec)
	if base == null:
		return null
	var tier := _pick_rarity(rng, spec)
	if tier == null:
		return null
	var chosen := _pick_affixes(rng, spec, base, tier)
	var item := HllGeneratedItem.new()
	item.kind = spec.kind
	item.base = base.id
	item.slot = _slot_of(base)
	item.rarity = tier.id
	item.generation = spec.generation
	item.origin = spec.origin
	for affix in chosen:
		item.affixes.append(affix.id)
	item.power = _power_of(base, tier, chosen)
	var prefixes: Array[String] = []
	var suffixes: Array[String] = []
	var clauses: Array[String] = []
	for affix in chosen:
		(prefixes if affix.position == HllAffix.PREFIX else suffixes).append(affix.display_name)
		clauses.append(affix.flavor)
	var named := _naming.build_name(
		rng, base.display_name, prefixes, suffixes, tier.rank, taken_names
	)
	item.display_name = named["name"]
	var written := _naming.build_flavor(rng, base.flavor, clauses)
	item.flavor = written["text"]
	_record(base, tier, chosen, named["marks"], written["marks"])
	return item


## The freshness of a finished item's parts, 0 to 1. Used to compare items in tests and to
## show how fresh a drop is.
func freshness(item: HllGeneratedItem) -> float:
	var total := novelty.score(StringName("base_" + item.kind), String(item.base))
	total += novelty.score(&"rarity", String(item.rarity))
	for id in item.affixes:
		total += novelty.score(&"affix", String(id))
	return total / float(2 + item.affixes.size())


# --- picks -------------------------------------------------------------------------


func _pick_base(rng: HllBattleRng, spec: HllItemSpec) -> HllItemPart:
	var registry_kind := catalog.kind_for(spec.kind)
	var pool := catalog.eligible(registry_kind, spec.stage, unlocks)
	if spec.forced_base != &"":
		var forced: HllItemPart = null
		for candidate in pool:
			if candidate.id == spec.forced_base:
				forced = candidate
		return forced
	if pool.is_empty():
		return null
	var weights: Array[float] = []
	for candidate in pool:
		weights.append(
			_fresh_weight(candidate.weight, StringName("base_" + spec.kind), String(candidate.id))
		)
	return pool[HllItemSeed.pick(rng, weights)]


func _pick_rarity(rng: HllBattleRng, spec: HllItemSpec) -> HllRarity:
	var pool: Array[HllRarity] = []
	var fallback: HllRarity = null
	for tier in catalog.rarities():
		if not tier.available_at(spec.stage) or not unlocks.is_unlocked(tier.unlock_id):
			continue
		fallback = tier
		if tier.rank >= spec.min_rarity:
			pool.append(tier)
	if pool.is_empty():
		pool = [fallback] if fallback != null else []
	if pool.is_empty():
		return null
	var weights: Array[float] = []
	for tier in pool:
		weights.append(float(tier.weight))
	return pool[HllItemSeed.pick(rng, weights)]


func _pick_affixes(
	rng: HllBattleRng, spec: HllItemSpec, base: HllItemPart, tier: HllRarity
) -> Array[HllAffix]:
	var wanted := rng.range_int(tier.affix_min, tier.affix_max)
	var chosen: Array[HllAffix] = []
	var groups: Dictionary = {}
	var prefixes := 0
	var suffixes := 0
	var leanings := PackedStringArray(spec.tags)
	leanings.append_array(base.tags)
	for _slot_index in wanted:
		var pool: Array[HllAffix] = []
		var weights: Array[float] = []
		for entry in catalog.parts_of(HllItemContent.KIND_AFFIX):
			var affix := entry as HllAffix
			if not _can_roll(affix, spec, tier, groups):
				continue
			if affix.position == HllAffix.PREFIX and prefixes >= MAX_PREFIXES:
				continue
			if affix.position == HllAffix.SUFFIX and suffixes >= MAX_SUFFIXES:
				continue
			var matches := 0
			for tag in affix.tags:
				if leanings.has(tag):
					matches += 1
			var weight := float(affix.weight) * (1.0 + TAG_BONUS * float(matches))
			pool.append(affix)
			weights.append(_fresh_weight(weight, &"affix", String(affix.id)))
		if pool.is_empty():
			break
		var picked := pool[HllItemSeed.pick(rng, weights)]
		chosen.append(picked)
		groups[picked.group] = true
		if picked.position == HllAffix.PREFIX:
			prefixes += 1
		else:
			suffixes += 1
	return _in_name_order(chosen)


func _can_roll(affix: HllAffix, spec: HllItemSpec, tier: HllRarity, groups: Dictionary) -> bool:
	return (
		affix.applies_to.has(String(spec.kind))
		and affix.min_rarity <= tier.rank
		and affix.available_at(spec.stage)
		and unlocks.is_unlocked(affix.unlock_id)
		and not groups.has(affix.group)
	)


## Prefixes first, then suffixes, each in the order they were rolled.
static func _in_name_order(chosen: Array[HllAffix]) -> Array[HllAffix]:
	var out: Array[HllAffix] = []
	for affix in chosen:
		if affix.position == HllAffix.PREFIX:
			out.append(affix)
	for affix in chosen:
		if affix.position == HllAffix.SUFFIX:
			out.append(affix)
	return out


static func _slot_of(base: HllItemPart) -> StringName:
	if base is HllGearBase:
		return (base as HllGearBase).slot
	if base is HllCosmeticDef:
		return (base as HllCosmeticDef).slot
	return (base as HllSkillDef).scope


## Gear and skills scale their base power by rarity; a cosmetic has no base power, so its
## style score grows with the rarity rank instead.
static func _power_of(base: HllItemPart, tier: HllRarity, chosen: Array[HllAffix]) -> int:
	var raw := 1.0
	if base is HllGearBase:
		raw = float((base as HllGearBase).base_power) * float(tier.power_pct) / 100.0
	elif base is HllSkillDef:
		raw = float((base as HllSkillDef).base_power) * float(tier.power_pct) / 100.0
	else:
		raw = 1.0 + float(tier.rank) * float(tier.power_pct) / 100.0
	var total := roundi(raw)
	for affix in chosen:
		total += affix.power_mod
	return clampi(total, 1, 999)


func _record(
	base: HllItemPart,
	tier: HllRarity,
	chosen: Array[HllAffix],
	name_marks: Array,
	flavor_marks: Array
) -> void:
	var kind_key := StringName("base_" + _kind_of(base))
	novelty.mark(kind_key, String(base.id))
	novelty.mark(&"rarity", String(tier.id))
	for affix in chosen:
		novelty.mark(&"affix", String(affix.id))
	for entry: Array in name_marks:
		novelty.mark(StringName(entry[0] as String), String(entry[1]))
	for entry: Array in flavor_marks:
		novelty.mark(StringName(entry[0] as String), String(entry[1]))


static func _kind_of(base: HllItemPart) -> String:
	if base is HllGearBase:
		return "gear"
	if base is HllSkillDef:
		return "skill"
	return "cosmetic"


func _fresh_weight(weight: float, kind: StringName, key: String) -> float:
	return weight * (STALE_FLOOR + (1.0 - STALE_FLOOR) * novelty.score(kind, key))
