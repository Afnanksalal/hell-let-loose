class_name HllGeneratedItem
extends RefCounted
## One item the generator built: a base part, a rarity and affixes, with a name and flavour
## text composed from them (D141). It is plain data, saved in the item section. `heirloom`
## is 0 for an item made in this generation, or the generation a cosmetic came from when
## it was passed on (D146).

const MAX_AFFIXES: int = 4
const MAX_NAME: int = 120
const MAX_FLAVOR: int = 480
const UID_PATTERN: String = "^g\\d{1,4}i\\d{1,6}$"

var uid: String = ""
var kind: StringName = &"gear"
var base: StringName = &""
var slot: StringName = &""
var rarity: StringName = &""
var affixes: Array[StringName] = []
var display_name: String = ""
var flavor: String = ""
var power: int = 1
## The generation the item was made in. It never changes, so a carried heirloom keeps it.
var generation: int = 1
## What produced it: a reward id, "craft:<recipe>" or "crate:<number>".
var origin: String = ""
## 0, or the generation this heirloom first belonged to.
var heirloom: int = 0
## How many generation changes it has been carried through.
var carried: int = 0


func is_heirloom() -> bool:
	return heirloom > 0


func to_dict() -> Dictionary:
	return {
		"uid": uid,
		"kind": kind,
		"base": base,
		"slot": slot,
		"rarity": rarity,
		"affixes": affixes.duplicate(),
		"name": display_name,
		"flavor": flavor,
		"power": power,
		"generation": generation,
		"origin": origin,
		"heirloom": heirloom,
		"carried": carried,
	}


## Builds an item from a dictionary that passed `schema`.
static func from_dict(raw: Dictionary) -> HllGeneratedItem:
	var item := HllGeneratedItem.new()
	item.uid = String(raw["uid"])
	item.kind = StringName(raw["kind"] as String)
	item.base = StringName(raw["base"] as String)
	item.slot = StringName(raw["slot"] as String)
	item.rarity = StringName(raw["rarity"] as String)
	for id: Variant in raw["affixes"]:
		item.affixes.append(StringName(id as String))
	item.display_name = String(raw["name"])
	item.flavor = String(raw["flavor"])
	item.power = int(raw["power"])
	item.generation = int(raw["generation"])
	item.origin = String(raw["origin"])
	item.heirloom = int(raw["heirloom"])
	item.carried = int(raw["carried"])
	return item


func duplicate_item() -> HllGeneratedItem:
	return HllGeneratedItem.from_dict(to_dict())


static func schema() -> Dictionary:
	var id := {"type": "string", "pattern": HllItemTables.ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"uid",
			"kind",
			"base",
			"slot",
			"rarity",
			"affixes",
			"name",
			"flavor",
			"power",
			"generation",
			"origin",
			"heirloom",
			"carried",
		],
		"fields":
		{
			"uid": {"type": "string", "pattern": UID_PATTERN},
			"kind": id,
			"base": id,
			"slot": id,
			"rarity": id,
			"affixes": {"type": "array", "max": MAX_AFFIXES, "items": id},
			"name": {"type": "string", "min": 1, "max": MAX_NAME},
			"flavor": {"type": "string", "min": 1, "max": MAX_FLAVOR},
			"power": {"type": "int", "min": 1, "max": 999},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"origin": {"type": "string", "min": 1, "max": 96},
			"heirloom": {"type": "int", "min": 0, "max": 9999},
			"carried": {"type": "int", "min": 0, "max": 9999},
		},
	}
