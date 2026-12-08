class_name HllEndingBosses
extends RefCounted
## The bosses of the epilogue cast (D240): the ones the party has actually beaten, read from
## the battle record (HllBossMemory.fights). A boss the party spared is a won night too, so
## it is in the record the same way. Each boss is named once, in id order, at most
## HllEndingCast.MAX_BOSSES of them.
##
## A generated monster (HllBossBattle.GENERATED_KEY) has no authored name; its wins are told
## as the Spare Parts Monster. A saved key that is not an id of the content, or a
## name the epilogue cannot print, is left out.

const THE: String = "The "


## [{id, name}] for the cast: the bosses with a won fight in `fights`.
static func of(fights: HllBossMemory, registry: HllRegistry = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if fights == null:
		return out
	var ids: Array = fights.fights.keys()
	ids.sort()
	for key: Variant in ids:
		if out.size() >= HllEndingCast.MAX_BOSSES:
			break
		var id := StringName(String(key))
		if not fights.defeated(id) or not HllEndingRules.is_id(String(id)):
			continue
		var name := name_of(id, registry)
		if not name.is_empty():
			out.append({"id": id, "name": name})
	return out


## The name the epilogue calls a boss, or "" when there is none that can be printed.
static func name_of(id: StringName, registry: HllRegistry = null) -> String:
	if String(id) == HllBossBattle.GENERATED_KEY:
		return HllContent.ui_text("endings.generated_boss")
	var def := HllBossData.boss(id, registry)
	if def == null:
		return ""
	var name := def.display_name.strip_edges()
	if HllEndingCast.name_problem(name).is_empty():
		return name
	# "The Mismatched Sock Monster" is one letter too long to print: it loses its article.
	if name.begins_with(THE) and HllEndingCast.name_problem(name.trim_prefix(THE)).is_empty():
		return name.trim_prefix(THE)
	return ""
