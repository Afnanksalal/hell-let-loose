class_name HllMechPlain
extends HllBossMechanic
## The mechanic of generated monsters: no rule of its own. Their personality comes from
## their parts and their quirk (see HllQuirks).


func id() -> StringName:
	return &"plain"
