class_name HllRecipe
extends HllItemPart
## A crafting recipe: one table verb and a set of ingredient ids make one result. The
## recipe is a secret until the player finds it by trying (D144). The ingredient list is a
## multiset, so a recipe may need the same ingredient twice.

const RESULT_KINDS: Array[StringName] = [&"gear", &"skill", &"cosmetic", &"ingredient"]

@export var verb: StringName = &""
@export var inputs: PackedStringArray = PackedStringArray()
@export var result_kind: StringName = &"gear"
@export var result_id: StringName = &""


## The key a recipe is found by: the verb and the sorted ingredient ids.
func key() -> String:
	return HllRecipe.make_key(verb, Array(inputs))


static func make_key(p_verb: StringName, ingredient_ids: Array) -> String:
	var names: Array[String] = []
	for entry: Variant in ingredient_ids:
		names.append(String(entry))
	names.sort()
	return "%s|%s" % [p_verb, ",".join(names)]
