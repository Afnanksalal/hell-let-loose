class_name HllVariety
extends RefCounted
## Builds dialog and narration from authored fragments and remembers what it has said,
## so a line is not repeated until everything it could say has been said.
##
## `compose(speaker, phase, state, topic)` joins an optional opener, one core sentence
## and an optional closer from the speaker's HllLinePack, then fills the `{slots}` from
## the campaign: the babies' names (quality `baby_names`), items and actions the party
## really has or did (flags such as `has_flashlight`, `vase_broken`), body states
## (`body_<state>` flags), bosses (`boss_<id>` flags), relationships (`rel_<who>`) and
## callbacks to storylets in the journal. A word that matches the state beats a
## generic one. The speaker's mood (see `mood_for`) leans toward fragments of its tone.
## Running gags advance one step each time they are told and then retire.
##
## Everything is deterministic from the campaign seed, the day and the history. The
## history (HllNovelty plus the gag steps) is the campaign section `variety`.

const SECTION: String = "variety"
const VERSION: int = 1
const KIND_LINE: StringName = &"line"
const KIND_FRAGMENT: StringName = &"frag"
const LEXICON: StringName = &"lexicon"
const SPEAKERS: Array[StringName] = [
	&"narrator", &"parents", &"dog", &"neighbours", &"babies", &"bosses"
]
const CANDIDATES: int = 12
const OPEN_CHANCE: float = 0.6
const CLOSE_CHANCE: float = 0.6
const GAG_GAP_DAYS: int = 1
const MAX_GAGS: int = 64
const MAX_NAME_LENGTH: int = 24
const MAX_NAMES: int = 6
const NAMES_QUALITY: StringName = &"baby_names"
const BOUND_WEIGHT: float = 5.0
const EVENT_CORE_WEIGHT: float = 6.0
const GAG_WEIGHT: float = 3.0

var novelty: HllNovelty = HllNovelty.new()

var _registry: HllRegistry
var _locale: HllLocale
## gag id -> {"stage": next step, "day": day of the last telling}
var _gags: Dictionary = {}
var _index: Dictionary = {}


## One composed line.
class Line:
	extends RefCounted
	var text: String = ""
	var speaker: StringName = &""
	## The speaker's name tag.
	var label: String = ""
	var tone: String = "dry"
	var mood: String = "dry"
	## Localization key of the core fragment.
	var key: String = ""
	## "<pack>.<fragment>" of everything that was used.
	var fragments: Array[String] = []
	## False when every line this speaker can build had been said already.
	var fresh: bool = true


## What a composition reads from the campaign.
class Context:
	extends RefCounted
	var state: CampaignState
	var phase: Phase.Id = Phase.Id.DAY
	var mood: String = "dry"
	var topic: StringName = &""
	var names: Array[String] = []
	## storylet id -> how far back in the journal it was last played (0 is the latest)
	var events: Dictionary = {}


func _init(p_registry: HllRegistry = null, p_locale: HllLocale = null) -> void:
	_registry = p_registry if p_registry != null else HllContent.shared()
	_locale = p_locale if p_locale != null else HllContent.locale()


# --- mood -------------------------------------------------------------------------


## The narrator's mood for the moment, from what the party did.
static func mood_for(state: CampaignState, phase: Phase.Id) -> String:
	if state.has_flag(&"night_lost"):
		return "dramatic"
	if float(state.get_q(&"suspicion", 0)) >= 60.0 or state.has_flag(&"bedtime_caught"):
		return "worried"
	if state.has_flag(&"night_won"):
		return "smug"
	for key: Variant in state.qualities:
		if String(key).begins_with("body_") and _truthy(state.qualities[key]):
			return "gross"
	if float(state.get_q(&"cookies_eaten", 0)) >= 2.0:
		return "giddy"
	if phase == Phase.Id.NIGHT or phase == Phase.Id.BEDTIME:
		return "sleepy"
	return "dry"


## The pack that speaks for a portrait of the story bubble.
static func speaker_for_portrait(portrait: StringName) -> StringName:
	if portrait == &"parent":
		return &"parents"
	if portrait == &"dog":
		return &"dog"
	if String(portrait).begins_with("baby"):
		return &"babies"
	return &"narrator"


## Who adds a remark to a story beat. The portrait's own pack answers most of the time;
## otherwise a neighbour (by day) or a boss (at night) chimes in, chosen from the seed.
func ambient_speaker(phase: Phase.Id, state: CampaignState, portrait: StringName) -> StringName:
	var own := speaker_for_portrait(portrait)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([state.rng_seed, state.day_index, int(phase), "ambient"])
	if own != &"narrator" or rng.randf() < 0.5:
		return own
	if phase == Phase.Id.NIGHT or phase == Phase.Id.BEDTIME:
		return &"bosses"
	return &"neighbours"


# --- composing --------------------------------------------------------------------


## One line for `speaker`, or null when there is no such pack. `topic` leans the line
## toward a quality or storylet the story is about. With `commit` the line is
## remembered (novelty, running gags); without it nothing changes.
func compose(
	speaker: StringName,
	phase: Phase.Id,
	state: CampaignState,
	topic: StringName = &"",
	commit: bool = true
) -> Line:
	var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, speaker) as HllLinePack
	if pack == null:
		return null
	if commit:
		novelty.set_day(state.day_index)
	var ctx := _context(state, phase, topic)
	var base := hash([state.rng_seed, state.day_index, int(phase), String(speaker), String(topic)])
	var made := _select(pack, ctx, base)
	if topic != &"" and (made.is_empty() or novelty.seen_count(KIND_LINE, made["line_key"]) > 0):
		# Everything about the topic has been said: fall back to the speaker's general lines.
		ctx.topic = &""
		var general := _select(pack, ctx, base)
		if (
			not general.is_empty()
			and (made.is_empty() or novelty.seen_count(KIND_LINE, general["line_key"]) == 0)
		):
			made = general
	if made.is_empty():
		return null
	return _finish(pack, made, ctx, commit)


## The best line for the context: a fresh one when any exists, else the least stale.
func _select(pack: HllLinePack, ctx: Context, base: int) -> Dictionary:
	var speaker := pack.id
	var pools := _pools(pack, ctx)
	if (pools["cores"] as Array).is_empty():
		return {}
	var best: Dictionary = {}
	var best_value := -1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = base
	for attempt in CANDIDATES:
		var made := _sample(pack, pools, ctx, rng)
		var value := _value(made)
		if value > best_value:
			best_value = value
			best = made
		if novelty.seen_count(KIND_LINE, made["line_key"]) == 0 and attempt >= 3:
			break
	if novelty.seen_count(KIND_LINE, best["line_key"]) > 0:
		var unseen := _search_unseen(pack, pools, ctx, base)
		if not unseen.is_empty():
			best = unseen
	return best


## Records a line someone else told (an authored narration cue), so the grammar never
## builds the same text for this speaker.
func remember(speaker: StringName, text: String) -> void:
	novelty.mark(KIND_LINE, "%s.%d" % [speaker, text.hash()])


func _finish(pack: HllLinePack, made: Dictionary, ctx: Context, commit: bool) -> Line:
	var line := Line.new()
	line.text = made["text"]
	line.speaker = pack.id
	line.label = _locale.text(
		HllRegistry.loc_key(HllContent.KIND_LINE_PACK, pack.id, HllLinePack.LABEL_FIELD), pack.label
	)
	line.tone = made["tone"]
	line.mood = ctx.mood
	line.key = made["core_key"]
	line.fresh = novelty.seen_count(KIND_LINE, made["line_key"]) == 0
	for used: String in made["fragments"]:
		line.fragments.append(used)
	if commit:
		novelty.mark(KIND_LINE, made["line_key"])
		for used: String in line.fragments:
			novelty.mark(KIND_FRAGMENT, used)
		var gag := String(made.get("gag", ""))
		if not gag.is_empty() and (_gags.has(gag) or _gags.size() < MAX_GAGS):
			_gags[gag] = {"stage": int(made["gag_stage"]) + 1, "day": ctx.state.day_index}
	return line


func _value(made: Dictionary) -> float:
	var total := 0.0
	var used: Array = made["fragments"]
	for fragment: String in used:
		total += novelty.score(KIND_FRAGMENT, fragment)
	var fragments := total / float(maxi(used.size(), 1))
	return novelty.score(KIND_LINE, made["line_key"]) * 10.0 + fragments


# --- candidates -------------------------------------------------------------------


func _context(state: CampaignState, phase: Phase.Id, topic: StringName) -> Context:
	var ctx := Context.new()
	ctx.state = state
	ctx.phase = phase
	ctx.topic = topic
	ctx.mood = mood_for(state, phase)
	ctx.names = _party_names(state)
	for i in state.journal.size():
		var entry := state.journal[i]
		if entry.get("kind") == HllStorySelector.JOURNAL_STORYLET:
			ctx.events[String(entry.get("id", ""))] = state.journal.size() - 1 - i
	return ctx


## The babies' names from the campaign, cleaned. Anything that is not short plain text is
## ignored, so a name can never smuggle a placeholder into a line.
static func _party_names(state: CampaignState) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = state.get_q(NAMES_QUALITY, [])
	if not raw is Array:
		return out
	for item: Variant in raw:
		if out.size() >= MAX_NAMES:
			break
		if not (item is String or item is StringName):
			continue
		var name := String(item).strip_edges()
		if name.is_empty() or name.length() > MAX_NAME_LENGTH:
			continue
		if name.contains("{") or name.contains("}") or name.contains("[") or name.contains("\n"):
			continue
		if not out.has(name):
			out.append(name)
	return out


func _pack_index(pack: HllLinePack) -> Dictionary:
	if _index.has(pack.id):
		return _index[pack.id]
	var by_role: Dictionary = {}
	for role in HllLinePack.ROLES:
		by_role[role] = []
	for fragment in pack.fragments:
		(by_role[String(fragment["role"])] as Array).append(fragment)
	_index[pack.id] = by_role
	return by_role


func _pools(pack: HllLinePack, ctx: Context) -> Dictionary:
	var by_role := _pack_index(pack)
	var cores: Array[Dictionary] = []
	var topical: Array[Dictionary] = []
	for fragment: Dictionary in by_role[HllLinePack.ROLE_CORE]:
		if not _usable(fragment, ctx):
			continue
		if String(fragment.get("topic", "")) == String(ctx.topic) and ctx.topic != &"":
			topical.append(fragment)
		elif not fragment.has("topic"):
			cores.append(fragment)
	if not topical.is_empty():
		cores = topical
	return {
		"pack": pack.id,
		"cores": cores,
		"opens": _edge_pool(by_role[HllLinePack.ROLE_OPEN], ctx),
		"closes": _edge_pool(by_role[HllLinePack.ROLE_CLOSE], ctx),
	}


func _edge_pool(list: Array, ctx: Context) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fragment: Dictionary in list:
		var topic := String(fragment.get("topic", ""))
		if topic.is_empty() or topic == String(ctx.topic):
			out.append(fragment)
	return out


## False for a core that waits for an event that has not happened or for a gag that is
## on another step or was told too recently.
func _usable(fragment: Dictionary, ctx: Context) -> bool:
	var event := String(fragment.get("event", ""))
	if not event.is_empty() and not ctx.events.has(event):
		return false
	var gag := String(fragment.get("gag", ""))
	if gag.is_empty():
		return true
	var told: Dictionary = _gags.get(gag, {})
	if int(told.get("stage", 0)) != int(fragment.get("stage", 0)):
		return false
	return told.is_empty() or ctx.state.day_index >= int(told["day"]) + GAG_GAP_DAYS


func _sample(
	pack: HllLinePack, pools: Dictionary, ctx: Context, rng: RandomNumberGenerator
) -> Dictionary:
	var cores: Array = pools["cores"]
	var core: Dictionary = cores[_pick(rng, cores, _core_weights(cores, pack.id, ctx))]
	var open: Dictionary = {}
	var close: Dictionary = {}
	var opens: Array = pools["opens"]
	var closes: Array = pools["closes"]
	if not opens.is_empty() and rng.randf() < OPEN_CHANCE:
		open = opens[_pick(rng, opens, _edge_weights(opens, pack.id, ctx, String(core["tone"])))]
	if not closes.is_empty() and rng.randf() < CLOSE_CHANCE:
		close = closes[_pick(
			rng, closes, _edge_weights(closes, pack.id, ctx, String(core["tone"]))
		)]
	return _build(pack, core, open, close, ctx, rng)


## Walks every opener, core and closer in a seeded order for a line not said yet.
func _search_unseen(pack: HllLinePack, pools: Dictionary, ctx: Context, base: int) -> Dictionary:
	var cores: Array = pools["cores"]
	var opens: Array = [{}]
	opens.append_array(pools["opens"])
	var closes: Array = [{}]
	closes.append_array(pools["closes"])
	var total := cores.size() * opens.size() * closes.size()
	var start := absi(base) % total
	var rng := RandomNumberGenerator.new()
	for step in total:
		var at := (start + step) % total
		var c := at % closes.size()
		var o := (at / closes.size()) % opens.size()
		var k := at / (closes.size() * opens.size())
		rng.seed = hash([base, at])
		var made := _build(pack, cores[k], opens[o], closes[c], ctx, rng)
		if novelty.seen_count(KIND_LINE, made["line_key"]) == 0:
			return made
	return {}


func _build(
	pack: HllLinePack,
	core: Dictionary,
	open: Dictionary,
	close: Dictionary,
	ctx: Context,
	rng: RandomNumberGenerator
) -> Dictionary:
	var parts: Array[String] = []
	var used: Array[String] = []
	for fragment: Dictionary in [open, core, close]:
		if fragment.is_empty():
			continue
		parts.append(_text(pack, fragment))
		used.append("%s.%s" % [pack.id, fragment["id"]])
	var words: Dictionary = {}
	var text := _tidy(_fill(" ".join(parts), ctx, rng, words, used))
	var line_key := "%s.%d" % [pack.id, text.hash()]
	return {
		"text": text,
		"tone": String(core["tone"]),
		"core_key": HllRegistry.loc_key(HllContent.KIND_LINE_PACK, pack.id, String(core["id"])),
		"fragments": used,
		"line_key": line_key,
		"gag": String(core.get("gag", "")),
		"gag_stage": int(core.get("stage", 0)),
	}


func _text(pack: HllLinePack, fragment: Dictionary) -> String:
	var key := HllRegistry.loc_key(HllContent.KIND_LINE_PACK, pack.id, String(fragment["id"]))
	return _locale.text(key, String(fragment["text"]))


func _core_weights(cores: Array, pack_id: StringName, ctx: Context) -> Array[float]:
	var out: Array[float] = []
	for fragment: Dictionary in cores:
		var weight := _tone_weight(String(fragment["tone"]), ctx.mood, "")
		if fragment.has("event"):
			weight *= EVENT_CORE_WEIGHT
		if fragment.has("gag"):
			weight *= GAG_WEIGHT
		out.append(weight * novelty.score(KIND_FRAGMENT, "%s.%s" % [pack_id, fragment["id"]]))
	return out


func _edge_weights(
	list: Array, pack_id: StringName, ctx: Context, core_tone: String
) -> Array[float]:
	var out: Array[float] = []
	for fragment: Dictionary in list:
		var weight := _tone_weight(String(fragment["tone"]), ctx.mood, core_tone)
		out.append(weight * novelty.score(KIND_FRAGMENT, "%s.%s" % [pack_id, fragment["id"]]))
	return out


static func _tone_weight(tone: String, mood: String, core_tone: String) -> float:
	if tone == core_tone and not core_tone.is_empty():
		return 4.0
	if tone == mood:
		return 4.0
	return 2.0 if tone == "dry" else 1.0


## An index chosen by weight. Weights that are all zero fall back to an even choice.
static func _pick(rng: RandomNumberGenerator, items: Array, weights: Array[float]) -> int:
	var total := 0.0
	for weight in weights:
		total += maxf(weight, 0.0)
	if total <= 0.0:
		return rng.randi() % items.size()
	var roll := rng.randf() * total
	for i in items.size():
		roll -= maxf(weights[i], 0.0)
		if roll < 0.0:
			return i
	return items.size() - 1


# --- slots ------------------------------------------------------------------------


func _fill(
	template: String,
	ctx: Context,
	rng: RandomNumberGenerator,
	words: Dictionary,
	used: Array[String]
) -> String:
	var out := template
	for name in HllLinePack.slots_in(template):
		var value := _value_for(name, ctx, rng, words, used)
		out = out.replace("{%s}" % name, value)
	return out


func _value_for(
	name: String, ctx: Context, rng: RandomNumberGenerator, words: Dictionary, used: Array[String]
) -> String:
	if HllLinePack.NUMBERS.has(name):
		if name == "day":
			return str(ctx.state.day_index + 1)
		return HllStorylet.format_value(ctx.state.get_q(StringName(name), 0))
	if not HllLinePack.SLOTS.has(name):
		return "that"
	if name == "name" and not ctx.names.is_empty():
		var index := rng.randi() % ctx.names.size()
		words[name] = ctx.names[index]
		return ctx.names[index]
	var avoid: String = String(words.get("name", "")) if name == "other" else ""
	var word := _word(name, ctx, rng, avoid)
	if word.is_empty():
		return "something"
	words[name] = _word_text(word)
	used.append("%s.%s" % [LEXICON, word["id"]])
	return String(words[name])


func _word_text(word: Dictionary) -> String:
	var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, LEXICON) as HllLinePack
	return _text(pack, word)


## A lexicon word for a slot: one that matches the campaign beats a generic one.
func _word(slot: String, ctx: Context, rng: RandomNumberGenerator, avoid: String) -> Dictionary:
	var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, LEXICON) as HllLinePack
	if pack == null:
		return {}
	var wanted := "name" if slot == "other" else slot
	var pool: Array[Dictionary] = []
	var weights: Array[float] = []
	for fragment: Dictionary in _pack_index(pack)[HllLinePack.ROLE_SLOT]:
		if String(fragment["slot"]) != wanted:
			continue
		if not avoid.is_empty() and _word_text(fragment) == avoid:
			continue
		var weight := _tone_weight(String(fragment["tone"]), ctx.mood, "")
		if fragment.has("event"):
			if not ctx.events.has(String(fragment["event"])):
				continue
			weight *= (
				BOUND_WEIGHT * (2.0 if int(ctx.events[String(fragment["event"])]) < 3 else 1.0)
			)
		elif fragment.has("key"):
			if not _truthy(ctx.state.get_q(StringName(fragment["key"]), 0)):
				continue
			weight *= BOUND_WEIGHT
		pool.append(fragment)
		weights.append(weight * novelty.score(KIND_FRAGMENT, "%s.%s" % [LEXICON, fragment["id"]]))
	if pool.is_empty():
		return {}
	return pool[_pick(rng, pool, weights)]


## Capitalizes the first letter of every sentence (a slot word can start one) and
## squeezes repeated spaces.
static func _tidy(text: String) -> String:
	var out := ""
	var start := true
	var previous := ""
	for i in text.length():
		var ch := text[i]
		if ch == " " and previous == " ":
			continue
		previous = ch
		if start and ch.to_upper() != ch.to_lower():
			out += ch.to_upper()
			start = false
			continue
		out += ch
		if ch == "." or ch == "!" or ch == "?":
			start = true
		elif ch != " " and ch != "*" and ch != '"' and ch != "'":
			start = false
	return out.strip_edges()


static func _truthy(value: Variant) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return float(value) > 0.0
	if value is String or value is StringName:
		return not String(value).is_empty()
	return false


# --- saving -----------------------------------------------------------------------


func to_dict() -> Dictionary:
	var gags: Dictionary = {}
	for gag: String in _gags:
		gags[gag] = [int(_gags[gag]["stage"]), int(_gags[gag]["day"])]
	return {"version": VERSION, "novelty": novelty.to_dict(), "gags": gags}


## Replaces this history with untrusted section data. Parts that are not valid are
## dropped; the rest is kept.
func load_dict(data: Variant) -> void:
	novelty = HllNovelty.new()
	_gags.clear()
	if not data is Dictionary:
		return
	var raw: Dictionary = data
	novelty = HllNovelty.from_dict(raw.get("novelty"))
	var gags: Variant = raw.get("gags")
	if not gags is Dictionary:
		return
	var names: Array = (gags as Dictionary).keys()
	names.sort()
	var id_regex := RegEx.create_from_string(HllLinePack.ID_PATTERN)
	for name: Variant in names:
		if _gags.size() >= MAX_GAGS:
			break
		var pair: Variant = (gags as Dictionary)[name]
		if not name is String or id_regex.search(name) == null or not pair is Array:
			continue
		var list: Array = pair
		if (
			list.size() != 2
			or not (list[0] is int or list[0] is float)
			or not (list[1] is int or list[1] is float)
		):
			continue
		var stage := float(list[0])
		var day := float(list[1])
		if (
			not is_finite(stage)
			or not is_finite(day)
			or stage < 0.0
			or stage > 10.0
			or day < 0.0
			or day > HllNovelty.MAX_DAY
		):
			continue
		_gags[name] = {"stage": int(stage), "day": int(day)}


func gag_stage(gag: String) -> int:
	return int((_gags.get(gag, {}) as Dictionary).get("stage", 0))


static func problem(data: Variant) -> String:
	return HllSchema.validate(data, schema())


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"required": ["version", "novelty", "gags"],
		"strict": true,
		"fields":
		{
			"version": {"type": "int", "min": VERSION, "max": VERSION},
			"novelty": HllNovelty.schema(),
			"gags":
			{
				"type": "dict",
				"max": MAX_GAGS,
				"key_max": 48,
				"values":
				{
					"type": "array",
					"min": 2,
					"max": 2,
					"items": {"type": "int", "min": 0, "max": HllNovelty.MAX_DAY}
				},
			},
		},
	}


static func default_section() -> Dictionary:
	return {"version": VERSION, "novelty": HllNovelty.default_section(), "gags": {}}
