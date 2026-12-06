class_name HllEndingCast
extends RefCounted
## Who the epilogue talks about, as the campaign knows them: the babies (with the actor
## ids the reputation uses), the parents, the dog, the neighbours and the bosses the party
## defeated. Names are player-facing text, so `problem` refuses names that are empty, too
## long or that hold template braces or control characters.

const MAX_BABIES: int = 6
const MAX_PARENTS: int = 4
const MAX_NEIGHBOURS: int = 8
const MAX_BOSSES: int = 12
const MAX_NAME: int = 24

## {"id": StringName (actor id), "name": String}
var babies: Array[Dictionary] = []
var parents: Array[String] = []
var dog: String = ""
var neighbours: Array[String] = []
## {"id": StringName, "name": String}
var bosses: Array[Dictionary] = []
## The generation that is ending, from 1.
var generation: int = 1


static func make(
	p_babies: Array[Dictionary],
	p_parents: Array[String],
	p_dog: String,
	p_neighbours: Array[String] = [],
	p_bosses: Array[Dictionary] = [],
	p_generation: int = 1
) -> HllEndingCast:
	var cast := HllEndingCast.new()
	cast.babies = p_babies
	cast.parents = p_parents
	cast.dog = p_dog
	cast.neighbours = p_neighbours
	cast.bosses = p_bosses
	cast.generation = p_generation
	return cast


## "" when the cast can be narrated, else the first problem.
func problem() -> String:
	var counts := _counts_problem()
	if not counts.is_empty():
		return counts
	var ids := _ids_problem()
	if not ids.is_empty():
		return ids
	return _plain_names_problem()


func _counts_problem() -> String:
	if babies.is_empty() or babies.size() > MAX_BABIES:
		return "there must be 1..%d babies" % MAX_BABIES
	if parents.is_empty() or parents.size() > MAX_PARENTS:
		return "there must be 1..%d parents" % MAX_PARENTS
	if neighbours.size() > MAX_NEIGHBOURS or bosses.size() > MAX_BOSSES:
		return "too many neighbours or bosses"
	if generation < 1 or generation > 10000:
		return "generation must be 1..10000"
	return ""


func _ids_problem() -> String:
	var seen: Dictionary = {}
	for list: Array[Dictionary] in [babies, bosses]:
		for entry in list:
			var id := String(entry.get("id", ""))
			if not HllEndingRules.is_id(id) or seen.has(id):
				return "'%s' is not a unique id" % id
			seen[id] = true
			var bad_name := name_problem(entry.get("name", ""))
			if not bad_name.is_empty():
				return bad_name
	return ""


func _plain_names_problem() -> String:
	var names: Array = parents.duplicate()
	names.append(dog)
	names.append_array(neighbours)
	for text: Variant in names:
		var bad := name_problem(text)
		if not bad.is_empty():
			return bad
	return ""


static func name_problem(text: Variant) -> String:
	if not text is String:
		return "a name must be text"
	var name := String(text).strip_edges()
	if name.is_empty() or name.length() > MAX_NAME:
		return "a name must be 1..%d characters" % MAX_NAME
	for i in name.length():
		var code := name.unicode_at(i)
		if code < 32 or code == 127 or name[i] in ["{", "}", "%", "[", "]"]:
			return "a name may not hold '%s'" % name[i]
	return ""


func baby_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for baby in babies:
		out.append(StringName(str(baby["id"])))
	return out
