class_name HllEndingComposer
extends RefCounted
## Builds the generation-end epilogue from parts: the core of the earned ending, then one
## beat for the parents, each baby, the dog, the neighbours, each defeated boss (up to
## MAX_BOSS_BEATS), what each baby grows up into, and a closing line. Each slot keeps the
## beats whose conditions hold and that this epilogue has not used, then only the ones the
## novelty source scores freshest, and picks one by the beats' weights from a seeded roll.
## A piece seen before plays again only once every fitting piece has been seen. Tokens are
## then filled with the cast's
## names and the party's own deeds, so the same seed and state give the same text and two
## campaigns almost never do.
##
## Tokens every text may use: {party} {parents} {parent} {dog} {neighbour} {memory}
## {generation} {next_generation} {days} {bosses}. BABY and LEGACY beats also have {baby}
## and {trait}, and their {memory} is that baby's own. BOSS beats also have {boss}.

const MAX_BOSS_BEATS: int = 3
const NOVELTY_KIND_CORE: StringName = &"ending_core"
const NOVELTY_KIND_BEAT: StringName = &"epilogue_beat"
## Novelty scores this close to the best count as equally fresh.
const FRESH_MARGIN: float = 0.0001
const COMMON_TOKENS: Array[String] = [
	"party",
	"parents",
	"parent",
	"dog",
	"neighbour",
	"memory",
	"generation",
	"next_generation",
	"days",
	"bosses",
]
const BABY_TOKENS: Array[String] = ["baby", "trait"]
const BOSS_TOKENS: Array[String] = ["boss"]

const TEXT_AND: String = "endings.and"
const TEXT_NO_MEMORY: String = "endings.no_memory"
const TEXT_NO_NEIGHBOUR: String = "endings.no_neighbour"

var _catalogue: HllEndingCatalogue
var _reputation: HllReputation
var _cast: HllEndingCast
var _facts: Dictionary
var _novelty: HllEndingNovelty
var _rng: RandomNumberGenerator
var _ending: StringName = &""
var _used: Dictionary = {}


## A composed epilogue.
class Epilogue:
	extends RefCounted
	var ending: StringName = &""
	var title: String = ""
	## {"subject": String, "piece": StringName, "text": String}, in reading order.
	var lines: Array[Dictionary] = []
	var problem: String = ""

	func ok() -> bool:
		return problem.is_empty() and not lines.is_empty()

	func plain_lines() -> Array[String]:
		var out: Array[String] = []
		for line in lines:
			out.append(String(line["text"]))
		return out

	func text() -> String:
		return "\n\n".join(plain_lines())


## Tokens a text of `subject` may use. CORE is -1.
static func allowed_tokens(subject: int) -> Array[String]:
	var out: Array[String] = COMMON_TOKENS.duplicate()
	if subject == HllEpilogueBeat.Subject.BABY or subject == HllEpilogueBeat.Subject.LEGACY:
		out.append_array(BABY_TOKENS)
	if subject == HllEpilogueBeat.Subject.BOSS:
		out.append_array(BOSS_TOKENS)
	return out


## Every {token} in `text`, in order of appearance.
static func tokens_in(text: String) -> Array[String]:
	var out: Array[String] = []
	var pattern := RegEx.new()
	pattern.compile("\\{([a-z_]+)\\}")
	for found in pattern.search_all(text):
		out.append(found.get_string(1))
	return out


static func compose(
	catalogue: HllEndingCatalogue,
	verdict: HllEndingJudge.Verdict,
	reputation: HllReputation,
	cast: HllEndingCast,
	facts: Dictionary,
	seed_value: int,
	novelty: HllEndingNovelty = null
) -> Epilogue:
	var out := Epilogue.new()
	out.problem = _input_problem(catalogue, verdict, cast, facts)
	if not out.problem.is_empty():
		return out
	var composer := HllEndingComposer.new()
	composer._catalogue = catalogue
	composer._reputation = reputation
	composer._cast = cast
	composer._facts = HllEndingJudge.normalized_facts(facts)
	if not composer._facts.has(&"babies"):
		composer._facts[&"babies"] = cast.babies.size()
	composer._novelty = novelty if novelty != null else HllEndingNovelty.new()
	composer._rng = RandomNumberGenerator.new()
	composer._rng.seed = seed_value
	composer._ending = verdict.ending
	composer._build(out)
	return out


static func _input_problem(
	catalogue: HllEndingCatalogue,
	verdict: HllEndingJudge.Verdict,
	cast: HllEndingCast,
	facts: Dictionary
) -> String:
	if verdict == null or not verdict.ok():
		return "there is no valid verdict"
	if catalogue.ending(verdict.ending) == null:
		return "unknown ending '%s'" % verdict.ending
	if cast == null:
		return "there is no cast"
	var cast_problem := cast.problem()
	if not cast_problem.is_empty():
		return cast_problem
	return HllEndingJudge.facts_problem(facts)


func _build(out: Epilogue) -> void:
	var ending := _catalogue.ending(_ending)
	out.ending = _ending
	var party_scope := _reputation.party_scope(_facts)
	var common := _common_tokens()
	out.title = _fill(
		HllEndingCatalogue.localized(
			HllEndingCatalogue.KIND_ENDING, _ending, "title", ending.title
		),
		common
	)
	out.lines.append(_core_line(ending, common))
	_add_beat(out, HllEpilogueBeat.Subject.PARENTS, party_scope, common)
	for baby in _cast.babies:
		_add_beat(out, HllEpilogueBeat.Subject.BABY, _baby_scope(baby), _baby_tokens(baby, common))
	_add_beat(out, HllEpilogueBeat.Subject.DOG, party_scope, common)
	_add_beat(out, HllEpilogueBeat.Subject.NEIGHBOURS, party_scope, common)
	for i in mini(_cast.bosses.size(), MAX_BOSS_BEATS):
		var tokens := common.duplicate()
		tokens["boss"] = String(_cast.bosses[i]["name"]).strip_edges()
		_add_beat(out, HllEpilogueBeat.Subject.BOSS, party_scope, tokens)
	for baby in _cast.babies:
		_add_beat(
			out, HllEpilogueBeat.Subject.LEGACY, _baby_scope(baby), _baby_tokens(baby, common)
		)
	_add_beat(out, HllEpilogueBeat.Subject.CLOSING, party_scope, common)


func _core_line(ending: HllEnding, tokens: Dictionary) -> Dictionary:
	var fields: Array[String] = []
	var keys: Array[StringName] = []
	var weights: Array[float] = []
	var texts := ending.cores()
	for i in texts.size():
		if texts[i].is_empty():
			continue
		fields.append("core_%s" % ["a", "b", "c"][i])
		keys.append(_core_key(fields[-1]))
		weights.append(1.0)
	var field := fields[_pick(NOVELTY_KIND_CORE, keys, weights)]
	_novelty.mark(NOVELTY_KIND_CORE, _core_key(field))
	var source := texts[["core_a", "core_b", "core_c"].find(field)]
	var text := HllEndingCatalogue.localized(HllEndingCatalogue.KIND_ENDING, _ending, field, source)
	return {"subject": "core", "piece": _core_key(field), "text": _fill(text, tokens)}


func _core_key(field: String) -> StringName:
	return StringName("%s_%s" % [_ending, field.trim_prefix("core_")])


func _add_beat(
	out: Epilogue, subject: int, scope: HllEndingRules.Scope, tokens: Dictionary
) -> void:
	var eligible := _eligible(subject, scope, true)
	if eligible.is_empty():
		eligible = _eligible(subject, scope, false)
	if eligible.is_empty():
		out.problem = "no %s beat fits" % subject_name(subject)
		return
	var weights: Array[float] = []
	for id in eligible:
		weights.append(float((_catalogue.beats[id] as HllEpilogueBeat).weight))
	var picked: StringName = eligible[_pick(NOVELTY_KIND_BEAT, eligible, weights)]
	_used[picked] = true
	_novelty.mark(NOVELTY_KIND_BEAT, picked)
	var beat_res := _catalogue.beats[picked] as HllEpilogueBeat
	var text := HllEndingCatalogue.localized(
		HllEndingCatalogue.KIND_BEAT, picked, "text", beat_res.text
	)
	out.lines.append(
		{"subject": subject_name(subject), "piece": picked, "text": _fill(text, tokens)}
	)


func _eligible(subject: int, scope: HllEndingRules.Scope, fresh_only: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _catalogue.beat_ids(subject):
		var beat := _catalogue.beats[id] as HllEpilogueBeat
		if fresh_only and _used.has(id):
			continue
		if not beat.endings.is_empty() and not beat.endings.has(_ending):
			continue
		if HllEndingRules.all_hold(beat.conditions, scope):
			out.append(id)
	return out


## The index of the pick among `keys`: only the keys the novelty source scores freshest
## take part (so nothing repeats while an unseen piece is left), then a weighted roll.
func _pick(kind: StringName, keys: Array[StringName], weights: Array[float]) -> int:
	var best := -1.0
	for key in keys:
		best = maxf(best, _novelty.score(kind, key))
	var fresh: Array[float] = []
	for i in keys.size():
		var score := _novelty.score(kind, keys[i])
		fresh.append(weights[i] if score >= best - FRESH_MARGIN else 0.0)
	return _roll(fresh)


## A weighted pick from the composer's own seeded generator.
func _roll(weights: Array[float]) -> int:
	var total := 0.0
	for weight in weights:
		total += weight
	var point := _rng.randf() * total
	for i in weights.size():
		point -= weights[i]
		if point < 0.0:
			return i
	return weights.size() - 1


func _baby_scope(baby: Dictionary) -> HllEndingRules.Scope:
	return _reputation.actor_scope(StringName(str(baby["id"])), _facts)


func _common_tokens() -> Dictionary:
	var baby_names: Array[String] = []
	for baby in _cast.babies:
		baby_names.append(String(baby["name"]).strip_edges())
	var parent_names: Array[String] = []
	for parent in _cast.parents:
		parent_names.append(parent.strip_edges())
	var neighbour := HllContent.ui_text(TEXT_NO_NEIGHBOUR)
	if not _cast.neighbours.is_empty():
		neighbour = _cast.neighbours[_rng.randi_range(0, _cast.neighbours.size() - 1)]
	return {
		"party": _join(baby_names),
		"parents": _join(parent_names),
		"parent": parent_names[_rng.randi_range(0, parent_names.size() - 1)],
		"dog": _cast.dog.strip_edges(),
		"neighbour": neighbour.strip_edges(),
		"memory": _memory_of(&""),
		"generation": str(_cast.generation),
		"next_generation": str(_cast.generation + 1),
		"days": str(int(_facts.get(&"days_played", 0))),
		"bosses": str(int(_facts.get(&"bosses_defeated", _cast.bosses.size()))),
	}


func _baby_tokens(baby: Dictionary, common: Dictionary) -> Dictionary:
	var actor := StringName(str(baby["id"]))
	var tokens := common.duplicate()
	tokens["baby"] = String(baby["name"]).strip_edges()
	tokens["memory"] = _memory_of(actor)
	tokens["trait"] = _trait_of(actor)
	return tokens


func _memory_of(actor: StringName) -> String:
	var top := _reputation.top_action(actor)
	var action := _catalogue.action(top)
	if action == null:
		return HllContent.ui_text(TEXT_NO_MEMORY)
	return HllEndingCatalogue.localized(
		HllEndingCatalogue.KIND_ACTION, top, "memory", action.memory
	)


func _trait_of(actor: StringName) -> String:
	var top := _reputation.top_axis(actor)
	var axis := _catalogue.axes.get(top["axis"]) as HllReputationAxis
	if axis == null:
		return HllContent.ui_text(TEXT_NO_MEMORY)
	var field := "low_word" if int(top["value"]) < 0 else "high_word"
	var source := axis.low_word if int(top["value"]) < 0 else axis.high_word
	return HllEndingCatalogue.localized(HllEndingCatalogue.KIND_AXIS, axis.id, field, source)


static func _join(names: Array[String]) -> String:
	if names.size() == 1:
		return names[0]
	var head := ", ".join(names.slice(0, names.size() - 1))
	return HllContent.ui_text(TEXT_AND) % [head, names[-1]]


static func _fill(text: String, tokens: Dictionary) -> String:
	return text.format(tokens)


static func subject_name(subject: int) -> String:
	return String(HllEpilogueBeat.Subject.keys()[subject]).to_lower()
