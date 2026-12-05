class_name HllItemStage
extends RefCounted
## The five age stages item parts are limited by (D089, D140): baby, toddler, kid, teen and
## adult, as ranks 0 to 4. The aging data names the same stages infancy to adulthood; this
## class maps one to the other so item code never depends on that spelling.

const BABY: int = 0
const TODDLER: int = 1
const KID: int = 2
const TEEN: int = 3
const ADULT: int = 4
const COUNT: int = 5
const IDS: Array[StringName] = [&"baby", &"toddler", &"kid", &"teen", &"adult"]
const AGING_IDS: Dictionary = {
	&"infancy": 0, &"toddlerhood": 1, &"childhood": 2, &"adolescence": 3, &"adulthood": 4
}


static func is_valid(stage: int) -> bool:
	return stage >= BABY and stage <= ADULT


## The stage name for a rank, or an empty name for a rank that does not exist.
static func id_of(stage: int) -> StringName:
	return IDS[stage] if is_valid(stage) else &""


## The rank of a stage name, or -1.
static func rank_of(id: StringName) -> int:
	return IDS.find(id)


## The rank of an aging-data stage name (infancy to adulthood), or -1.
static func from_aging(aging_id: StringName) -> int:
	return int(AGING_IDS.get(aging_id, -1))
