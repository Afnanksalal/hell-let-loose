class_name HllSkillDef
extends HllItemPart
## One skill a character can learn. `scope` says where it is used (D141).

const SCOPES: Array[StringName] = [&"battle", &"household"]

@export var scope: StringName = &"battle"
@export_range(1, 20) var base_power: int = 1
