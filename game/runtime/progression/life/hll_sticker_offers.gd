class_name HllStickerOffers
extends RefCounted
## Today's sticker stand (D228): a few shop cosmetics a player may buy with stickers. The pick
## is deterministic from the campaign seed and the day, so every peer sees the same stand, and
## a different handful each day. Only cosmetics the shop sells, that suit the youngest stage
## and that are unlocked are on offer; the ones the player owns are left out on their machine.

const PER_DAY: int = 4


## The ids on offer on `day` for a party whose youngest stage is `stage`, sorted by id. `owned`
## is `func(id: StringName) -> bool` (the player's own file), or an invalid Callable.
static func today(
	seed_value: int,
	day: int,
	stage: int,
	unlocks: Object,
	owned: Callable = Callable(),
	catalog: HllItemCatalog = null
) -> Array[StringName]:
	var known := catalog if catalog != null else HllItemCatalog.shared()
	var pool: Array[StringName] = []
	for part in known.parts_of(HllItemContent.KIND_COSMETIC):
		var cosmetic := part as HllCosmeticDef
		if cosmetic == null or cosmetic.shop_cost < 1 or not cosmetic.available_at(stage):
			continue
		if not bool(unlocks.call("is_unlocked", cosmetic.unlock_id)):
			continue
		if owned.is_valid() and bool(owned.call(cosmetic.id)):
			continue
		pool.append(cosmetic.id)
	pool.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var rng := HllBattleRng.from_seed(HllItemSeed.derive(seed_value, "stickers:%d" % day))
	var out: Array[StringName] = []
	while not pool.is_empty() and out.size() < PER_DAY:
		out.append(pool.pop_at(rng.range_int(0, pool.size() - 1)))
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## The sticker price of a shop cosmetic, or 0.
static func price_of(id: StringName, catalog: HllItemCatalog = null) -> int:
	var known := catalog if catalog != null else HllItemCatalog.shared()
	var cosmetic := known.part(HllItemContent.KIND_COSMETIC, id) as HllCosmeticDef
	return cosmetic.shop_cost if cosmetic != null else 0
