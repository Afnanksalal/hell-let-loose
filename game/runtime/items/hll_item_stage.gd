class_name HllItemStage
extends RefCounted
## The five age stages item parts are limited by (D089, D140): baby, toddler, kid, teen and
## adult, as ranks 0 to 4, the same ids as the aging data (D220). `from_aging` also reads the
## names older builds used (infancy to adulthood) through HllStageNames.

const BABY: int = 0
const TODDLER: int = 1
const KID: int = 2
const TEEN: int = 3
const ADULT: int = 4
const COUNT: int = 5
const IDS: Array[StringName] = HllStageNames.IDS


static func is_valid(stage: int) -> bool:
	return stage >= BABY and stage <= ADULT


## The stage name for a rank, or an empty name for a rank that does not exist.
static func id_of(stage: int) -> StringName:
	return IDS[stage] if is_valid(stage) else &""


## The rank of a stage name, or -1.
static func rank_of(id: StringName) -> int:
	return IDS.find(id)


## The rank of an aging-data stage id, or of a name an older build used, or -1.
static func from_aging(aging_id: StringName) -> int:
	return HllStageNames.index_of(aging_id)
