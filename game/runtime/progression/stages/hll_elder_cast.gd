class_name HllElderCast
extends RefCounted
## Makes the grown-ups of the next generation from the finished one (D153). Pure and
## deterministic: the same finished payload, history and data always give the same cast, and
## the inputs are never changed.
##
## Who: every character who reached the final stage becomes an elder, ranked by how much a
## parent they were (their traits weighted by `parent_score`): the first `max_parents` are
## parents, the next `max_neighbours` are neighbours and the rest, and every character who did
## not reach the final stage, are echoes: remembered, with no presence.
## Personality: traits come from what the character actually did (the stage book's history by
## verb trait), with a small seeded nudge from the character id so ties do not all land alike.
## History: `known_for` is the character's most used verbs and `remembered` the chronicle
## records they are tied to by kind, strongest first.
## Nothing here reads or writes a resource, upgrade, item or cosmetic.

## Chronicle record kind -> the trait it speaks to.
const AFFINITY: Dictionary = {
	"friend": "warmth",
	"foe": "courage",
	"skill": "wit",
	"habit": "order",
	"story": "mischief",
}
const KNOWN_FOR_COUNT: int = 3


## The next generation's stage book. `old_payload` is the finished campaign payload (plain
## data); `old_book` is its stage book (may be empty).
static func derive(
	old_payload: Dictionary,
	old_book: HllStageBook,
	catalogue: HllStageCatalogue,
	config: HllElderConfig
) -> HllStageBook:
	var out := HllStageBook.new()
	var legacy := HllLegacy.from_dict(old_payload["legacy"])
	var final_index := catalogue.final_index()
	var candidates: Array[HllElder] = []
	var actors: Array = legacy.stages.keys()
	actors.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for actor: StringName in actors:
		if candidates.size() >= HllStageBook.MAX_ELDERS:
			break
		var elder := HllElder.new()
		elder.id = actor
		elder.origin_generation = legacy.generation
		elder.traits = _traits_of(actor, old_book, config)
		elder.known_for = _known_for(actor, old_book, elder, catalogue)
		elder.remembered = _remembered(old_payload, elder, config)
		elder.role = (
			HllElderConfig.ROLE_NEIGHBOUR
			if legacy.stage_of(actor) >= final_index
			else HllElder.ROLE_ECHO
		)
		candidates.append(elder)
	_assign_roles(candidates, config)
	for elder in candidates:
		out.elders[elder.id] = elder
	return out


## Higher is more parent-like.
static func parent_rank(elder: HllElder, config: HllElderConfig) -> int:
	var score := 0
	for trait_id: StringName in config.parent_score:
		score += int(config.parent_score[trait_id]) * int(elder.traits.get(trait_id, 0))
	return score


static func _assign_roles(candidates: Array[HllElder], config: HllElderConfig) -> void:
	var adults: Array[HllElder] = []
	for elder in candidates:
		if elder.role != HllElder.ROLE_ECHO:
			adults.append(elder)
	adults.sort_custom(
		func(a: HllElder, b: HllElder) -> bool:
			var ra := parent_rank(a, config)
			var rb := parent_rank(b, config)
			return ra > rb or (ra == rb and String(a.id) < String(b.id))
	)
	for i in adults.size():
		if i < config.max_parents:
			adults[i].role = HllElderConfig.ROLE_PARENT
		elif i < config.max_parents + config.max_neighbours:
			adults[i].role = HllElderConfig.ROLE_NEIGHBOUR
		else:
			adults[i].role = HllElder.ROLE_ECHO


static func _traits_of(
	actor: StringName, old_book: HllStageBook, config: HllElderConfig
) -> Dictionary:
	var tallies: Dictionary = {}
	if old_book != null and old_book.history.has(actor):
		tallies = (old_book.history[actor] as Dictionary)["traits"]
	var weights: Dictionary = {}
	var total := 0
	for trait_id in HllStageProfile.TRAITS:
		var nudge := ("%s:%s" % [actor, trait_id]).hash() % 7
		var weight := int(tallies.get(String(trait_id), 0)) * 8 + nudge
		weights[trait_id] = weight
		total += weight
	var out: Dictionary = {}
	for trait_id in HllStageProfile.TRAITS:
		out[trait_id] = clampi(
			(
				config.trait_base
				+ roundi(float(config.trait_span) * float(weights[trait_id]) / float(total))
			),
			0,
			100
		)
	return out


static func _known_for(
	actor: StringName, old_book: HllStageBook, elder: HllElder, catalogue: HllStageCatalogue
) -> Array[StringName]:
	var verbs: Dictionary = {}
	if old_book != null and old_book.history.has(actor):
		verbs = (old_book.history[actor] as Dictionary)["verbs"]
	var ids: Array = verbs.keys()
	ids.sort_custom(
		func(a: Variant, b: Variant) -> bool:
			var ca := int(verbs[a])
			var cb := int(verbs[b])
			return ca > cb or (ca == cb and String(a) < String(b))
	)
	var out: Array[StringName] = []
	for verb: Variant in ids:
		if out.size() < KNOWN_FOR_COUNT:
			out.append(StringName(verb as String))
	if out.is_empty():
		out.append(_fallback_verb(elder.dominant_trait(), catalogue))
	return out


## The adult stage's first verb of the trait, else its first verb: what a character with no
## recorded verbs is credited with.
static func _fallback_verb(trait_id: StringName, catalogue: HllStageCatalogue) -> StringName:
	var adult := catalogue.at(catalogue.final_index())
	for item in adult.verbs:
		if StringName(item["trait"] as String) == trait_id:
			return StringName(item["id"] as String)
	return StringName(adult.verbs[0]["id"] as String)


static func _remembered(
	old_payload: Dictionary, elder: HllElder, config: HllElderConfig
) -> Array[String]:
	var ranked: Array[Dictionary] = []
	var records: Dictionary = old_payload["chronicle"]["records"]
	for id: Variant in records:
		var record: Dictionary = records[id]
		var table: Dictionary = old_payload["habits" if record["table"] == "habits" else "memory"]
		var strength := float(
			((table["entries"] as Dictionary).get(id, {}) as Dictionary).get("strength", 0.0)
		)
		var liked := String(AFFINITY.get(record["kind"], "")) == String(elder.dominant_trait())
		ranked.append({"id": String(id), "strength": strength, "liked": liked})
	ranked.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a["liked"] != b["liked"]:
				return a["liked"]
			if not is_equal_approx(float(a["strength"]), float(b["strength"])):
				return float(a["strength"]) > float(b["strength"])
			return String(a["id"]) < String(b["id"])
	)
	var out: Array[String] = []
	for item in ranked:
		if out.size() < mini(config.remembered_per_elder, HllElder.MAX_KNOWN):
			out.append(item["id"])
	return out
