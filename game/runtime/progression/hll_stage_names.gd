class_name HllStageNames
extends RefCounted
## The one list of life stage ids (D220): baby, toddler, kid, teen and adult. Builds before
## D220 named the stages infancy, toddlerhood, childhood, adolescence and adulthood in
## `stages.json` and in the inheritance data. `from_old` maps those names to the new ids and
## `migrate_legacy` repairs a `legacy` save section that holds a stage as one of the old names
## (a stage in a save is normally an index, which never changed).

const IDS: Array[StringName] = [&"baby", &"toddler", &"kid", &"teen", &"adult"]
const OLD: Dictionary = {
	&"infancy": &"baby",
	&"toddlerhood": &"toddler",
	&"childhood": &"kid",
	&"adolescence": &"teen",
	&"adulthood": &"adult",
}


## The id a stage name stands for today: an old name becomes its new id, a new id stays, and
## anything else gives &"".
static func from_old(name: StringName) -> StringName:
	if IDS.has(name):
		return name
	return OLD.get(name, &"") as StringName


## The index of a stage given as an index or as a name (old or new), or -1.
static func index_of(value: Variant) -> int:
	if value is int:
		return int(value) if int(value) >= 0 and int(value) < IDS.size() else -1
	if value is String or value is StringName:
		return IDS.find(from_old(StringName(str(value))))
	return -1


## Turns every stage of a saved `legacy` section that is a name into its index. Entries that
## are already whole numbers, and entries that fit no stage, are left for the schema to judge.
## Returns how many entries changed.
static func migrate_legacy(legacy: Dictionary) -> int:
	var changed := 0
	var stages: Variant = legacy.get("stages")
	if not stages is Dictionary:
		return 0
	for actor: Variant in stages as Dictionary:
		var entry: Variant = (stages as Dictionary)[actor]
		if not entry is Dictionary or not (entry as Dictionary).has("stage"):
			continue
		var value: Variant = (entry as Dictionary)["stage"]
		if value is String or value is StringName:
			var index := index_of(value)
			if index >= 0:
				(entry as Dictionary)["stage"] = index
				changed += 1
	return changed
