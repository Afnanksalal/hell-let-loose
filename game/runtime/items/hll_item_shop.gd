class_name HllItemShop
extends RefCounted
## The sticker shop and the link to personal data (D145, D148). Cosmetics with a shop cost
## in the catalogue are sold for stickers through HllPersonalProgress, the same way as the
## shop cosmetics in rewards.json: a purchase is atomic, a cosmetic is bought once, and the
## player's own file is the only thing that changes. `add_shop_cosmetics` is the hook
## HllProgressData.load_default calls so the personal progress file accepts them.

const MAX_SHOP: int = 60


## Adds the catalogue's shop cosmetics to a rewards dictionary (rewards.json shape) that
## has a "cosmetics" table. Existing entries win.
static func add_shop_cosmetics(raw: Dictionary) -> void:
	if not raw.get("cosmetics") is Dictionary:
		return
	var table: Dictionary = raw["cosmetics"]
	var shop := HllItemCatalog.shared().shop_cosmetics()
	var ids: Array = shop.keys()
	ids.sort()
	for id: StringName in ids:
		if table.has(String(id)) or table.size() >= HllProgressData.MAX_ENTRIES:
			continue
		table[String(id)] = {"cost": int(shop[id])}


## Buys a shop cosmetic for stickers. The character's stage and the unlocks decide whether
## the shop shows it; the sticker balance and ownership are checked by the personal
## progress itself.
static func buy_cosmetic(
	personal: HllPersonalProgress,
	cosmetic_id: StringName,
	stage: int,
	unlocks: HllItemUnlocks,
	catalog: HllItemCatalog = null
) -> HllItemResult:
	var known := catalog if catalog != null else HllItemCatalog.shared()
	var cosmetic := known.part(HllItemContent.KIND_COSMETIC, cosmetic_id) as HllCosmeticDef
	if cosmetic == null or cosmetic.shop_cost < 1:
		return HllItemResult.refuse(
			HllItemResult.Status.UNKNOWN_COSMETIC, "the shop does not sell that"
		)
	if not HllItemStage.is_valid(stage) or not cosmetic.available_at(stage):
		return HllItemResult.refuse(HllItemResult.Status.LOCKED, "not for this age")
	if not unlocks.is_unlocked(cosmetic.unlock_id):
		return HllItemResult.refuse(HllItemResult.Status.LOCKED, "not unlocked yet")
	var bought := personal.buy_cosmetic(cosmetic_id)
	if bought.ok():
		var done := HllItemResult.new()
		done.outcome = HllItemResult.Outcome.BOUGHT
		done.text = "%s is yours. %s" % [cosmetic.display_name, cosmetic.flavor]
		return done
	return HllItemResult.refuse(_map(bought.status), bought.message)


## Adds the base id of every cosmetic the household owns (made, dropped or heirloom) to
## the player's unlock list. Returns how many were new. Nothing is ever removed.
static func mirror_owned_cosmetics(section: HllItemSection, player: HllPlayerData) -> int:
	var added := 0
	for entry in section.items_of_kind(&"cosmetic"):
		if player.unlock(entry.base):
			added += 1
	return added


static func _map(status: HllProgressResult.Status) -> HllItemResult.Status:
	match status:
		HllProgressResult.Status.ALREADY_OWNED:
			return HllItemResult.Status.ALREADY_OWNED
		HllProgressResult.Status.INSUFFICIENT:
			return HllItemResult.Status.INSUFFICIENT
		HllProgressResult.Status.UNKNOWN_COSMETIC:
			return HllItemResult.Status.UNKNOWN_COSMETIC
		HllProgressResult.Status.LEDGER_FULL:
			return HllItemResult.Status.FULL
	return HllItemResult.Status.INVALID
