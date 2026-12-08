class_name HllCosmeticDef
extends HllItemPart
## One cosmetic. A cosmetic with a `shop_cost` can be bought with stickers (D081); every
## cosmetic can also drop, be crafted and be passed on as an heirloom (D146).

const SLOTS: Array[StringName] = [
	&"hat", &"face", &"outfit", &"shoes", &"held", &"aura", &"trail", &"buddy"
]

@export var slot: StringName = &"hat"
## Stickers it costs in the shop, or 0 when the shop does not sell it.
@export_range(0, 99) var shop_cost: int = 0
