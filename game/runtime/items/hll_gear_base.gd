class_name HllGearBase
extends HllItemPart
## One kind of gear. The generator turns a base into a named item by adding a rarity and
## affixes (D141).

const SLOTS: Array[StringName] = [&"hand", &"head", &"body", &"feet", &"back", &"charm"]

@export var slot: StringName = &"hand"
@export_range(1, 20) var base_power: int = 1
