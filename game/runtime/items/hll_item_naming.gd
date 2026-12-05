class_name HllItemNaming
extends RefCounted
## Builds the generated name and flavour text of an item from parts (D142). A name is a
## template from game/data/items/naming.json filled with the base name, the affix words and
## a title, an owner or a nickname. The builder draws several candidate names, drops any
## the save already has and keeps the one whose parts are freshest in the novelty history.
## No two items in one save share a name: when every candidate is taken, the best one gets
## a number ("the Second", "the Third").

const CANDIDATES: int = 8
const MAX_NAME_LENGTH: int = 100
const ORDINALS: Array[String] = [
	"Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth"
]

var _tables: HllItemTables
var _novelty: HllItemNovelty


func _init(p_tables: HllItemTables, p_novelty: HllItemNovelty) -> void:
	_tables = p_tables
	_novelty = p_novelty


## The name of an item. `taken` holds the lower-case names this save already used. Returns
## {"name": String, "marks": Array of [kind, key]} so the caller can record the parts.
func build_name(
	rng: HllBattleRng,
	base_name: String,
	prefixes: Array[String],
	suffixes: Array[String],
	rarity_rank: int,
	taken: Dictionary
) -> Dictionary:
	var usable := _usable_templates(prefixes, suffixes, rarity_rank)
	var best_name := ""
	var best_score := -1.0
	var best_marks: Array = []
	for _attempt in CANDIDATES:
		var draw := _draw_candidate(rng, usable, base_name, prefixes, suffixes)
		var candidate: String = draw["name"]
		if candidate.length() > MAX_NAME_LENGTH or taken.has(candidate.to_lower()):
			continue
		if float(draw["score"]) > best_score:
			best_score = float(draw["score"])
			best_name = candidate
			best_marks = draw["marks"]
	if best_name.is_empty():
		best_name = _numbered(base_name, taken)
		best_marks = [["name_template", "plain"]]
	return {"name": best_name, "marks": best_marks}


## The flavour text: the base's line, a clause for each affix and a closing line with
## filled-in details. Never longer than HllGeneratedItem.MAX_FLAVOR.
func build_flavor(rng: HllBattleRng, base_flavor: String, clauses: Array[String]) -> Dictionary:
	var closer_text := ""
	var marks: Array = []
	var closers := _tables.strings("closers")
	var index := _pick_fresh(rng, &"closer", closers.size())
	closer_text = closers[index]
	marks.append(["closer", str(index)])
	for field in HllItemTables.CLOSER_FIELDS:
		if closer_text.contains("{%s}" % field):
			var list_name := "smells" if field.begins_with("smell") else field + "s"
			var words := _tables.strings(list_name)
			var word_index := _pick_fresh(rng, StringName(list_name), words.size())
			closer_text = closer_text.replace("{%s}" % field, words[word_index])
			marks.append([list_name, str(word_index)])
	var parts: Array[String] = [base_flavor]
	for clause in clauses:
		parts.append(clause)
	parts.append(closer_text)
	var text := " ".join(parts)
	while text.length() > HllGeneratedItem.MAX_FLAVOR and parts.size() > 2:
		parts.remove_at(parts.size() - 2)
		text = " ".join(parts)
	if text.length() > HllGeneratedItem.MAX_FLAVOR:
		text = text.substr(0, HllGeneratedItem.MAX_FLAVOR)
	return {"text": text, "marks": marks}


## A nudge for a table with a run of duds: the tags of the recipe's ingredients in a hint
## template.
func build_hint(rng: HllBattleRng, verb: StringName, tag_a: String, tag_b: String) -> String:
	var hints := _tables.strings("hints")
	var index := _pick_fresh(rng, &"hint", hints.size())
	_novelty.mark(&"hint", str(index))
	return hints[index].format(
		{"a": tag_a, "b": tag_b, "verb": String(_tables.verb(verb).get("name", verb)).to_lower()}
	)


## The message of a failed try: opener, result and closer. `locked` picks the "not ready"
## line instead of the result.
func build_dud(rng: HllBattleRng, locked: bool) -> String:
	var openers := _tables.strings("dud_openers")
	var middles := _tables.strings("dud_locked" if locked else "dud_results")
	var closers := _tables.strings("dud_closers")
	var first := _pick_fresh(rng, &"dud_opener", openers.size())
	var second := _pick_fresh(rng, &"dud_locked" if locked else &"dud_result", middles.size())
	var third := _pick_fresh(rng, &"dud_closer", closers.size())
	_novelty.mark(&"dud_opener", str(first))
	_novelty.mark(&"dud_locked" if locked else &"dud_result", str(second))
	_novelty.mark(&"dud_closer", str(third))
	return "%s %s %s" % [openers[first], middles[second], closers[third]]


func crate_name(rng: HllBattleRng) -> String:
	var names := _tables.strings("crate_names")
	var index := _pick_fresh(rng, &"crate_name", names.size())
	_novelty.mark(&"crate_name", str(index))
	return names[index]


# --- internals ---------------------------------------------------------------------


func _usable_templates(
	prefixes: Array[String], suffixes: Array[String], rarity_rank: int
) -> Array[int]:
	var out: Array[int] = []
	var templates := _tables.templates()
	for i in templates.size():
		var entry := templates[i]
		if rarity_rank < int(entry["min_rarity"]) or rarity_rank > int(entry["max_rarity"]):
			continue
		var needs: Array = entry["needs"]
		if needs.has("pre") and prefixes.is_empty():
			continue
		if needs.has("suf") and suffixes.is_empty():
			continue
		out.append(i)
	return out


func _draw_candidate(
	rng: HllBattleRng,
	usable: Array[int],
	base_name: String,
	prefixes: Array[String],
	suffixes: Array[String]
) -> Dictionary:
	var templates := _tables.templates()
	var picked := usable[_pick_fresh_of(rng, &"name_template", usable)]
	var entry := templates[picked]
	var text: String = entry["text"]
	var fields: Dictionary = {
		"base": base_name,
		"pre": " ".join(prefixes),
		"suf": " and ".join(suffixes),
	}
	var marks: Array = [["name_template", str(picked)]]
	var score := _novelty.score(&"name_template", str(picked))
	var used := 1.0
	for field: String in ["title", "owner", "nick"]:
		if text.contains("{%s}" % field):
			var words := _tables.strings(field + "s")
			var index := _pick_fresh(rng, StringName("name_" + field), words.size())
			fields[field] = words[index]
			marks.append(["name_" + field, str(index)])
			score += _novelty.score(StringName("name_" + field), str(index))
			used += 1.0
	return {"name": text.format(fields), "score": score / used, "marks": marks}


## Picks an index of 0..count-1, weighting each by how fresh it is. Draws exactly one
## number, so the stream of the generator does not depend on the history's size.
func _pick_fresh(rng: HllBattleRng, kind: StringName, count: int) -> int:
	var weights: Array[float] = []
	for i in count:
		weights.append(0.1 + 0.9 * _novelty.score(kind, str(i)))
	return HllItemSeed.pick(rng, weights)


func _pick_fresh_of(rng: HllBattleRng, kind: StringName, choices: Array[int]) -> int:
	var weights: Array[float] = []
	for choice in choices:
		weights.append(0.1 + 0.9 * _novelty.score(kind, str(choice)))
	return HllItemSeed.pick(rng, weights)


func _numbered(base_name: String, taken: Dictionary) -> String:
	for ordinal in ORDINALS:
		var candidate := "%s the %s" % [base_name, ordinal]
		if not taken.has(candidate.to_lower()):
			return candidate
	var number := ORDINALS.size() + 2
	while taken.has(("%s No. %d" % [base_name, number]).to_lower()):
		number += 1
	return "%s No. %d" % [base_name, number]
