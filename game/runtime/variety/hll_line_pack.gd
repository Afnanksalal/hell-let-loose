class_name HllLinePack
extends Resource
## The authored lines of one speaker, as small fragments a grammar joins into sentences.
## The pack id is the speaker (`narrator`, `parents`, `dog`, `neighbours`, `babies`,
## `bosses`) and `lexicon` holds the words that fill slots for everyone.
##
## A fragment is a Dictionary:
##   id      lower snake case, unique in the pack (also the last part of its text key)
##   role    open, core or close (a line is open? + core + close?), or slot (a word or
##           phrase that fills a `{slot}`)
##   tone    one of TONES. The speaker's mood decides which tones are preferred.
##   text    the sentence. Core, open and close text may hold `{slot}` placeholders.
## and optionally:
##   topic   core, open or close only: the line is about this topic (a quality or a
##           storylet id the story names); a topic call prefers matching cores.
##   slot    slot role only: which placeholder the text fills (one of SLOTS)
##   key     slot role only: a campaign quality; the word is preferred while it is true
##   event   core or slot: a storylet id; usable only after the party really played it
##   gag     core only: a running gag. `stage` (0, 1, 2 ...) is the step it is on; each
##           use moves the gag one step on, so the joke evolves and then retires.
##
## Texts reach players through the localization catalogue by `linepack.<pack>.<fragment>`.

const ROLE_OPEN: String = "open"
const ROLE_CORE: String = "core"
const ROLE_CLOSE: String = "close"
const ROLE_SLOT: String = "slot"
const ROLES: Array[String] = [ROLE_OPEN, ROLE_CORE, ROLE_CLOSE, ROLE_SLOT]
const TONES: Array[String] = ["dry", "dramatic", "worried", "smug", "sleepy", "giddy", "gross"]
## Placeholders a line may use that a lexicon word fills.
const SLOTS: Array[String] = [
	"name", "other", "item", "place", "action", "body", "boss", "relative", "parent", "callback"
]
## Placeholders filled from a campaign number.
const NUMBERS: Array[String] = ["suspicion", "cookies_eaten", "day"]
const FIELDS: Array[String] = [
	"id", "role", "tone", "text", "topic", "slot", "key", "event", "gag", "stage"
]
const MAX_TEXT: int = 280
const MAX_FRAGMENTS: int = 400
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,47}$"
const LABEL_FIELD: String = "label"

static var _slot_regex: RegEx = null
static var _id_regex: RegEx = null

@export var id: StringName = &""
## The speaker's name tag.
@export var label: String = ""
@export var fragments: Array[Dictionary] = []


## Every problem with the pack, sorted. Empty when it is usable.
func problems() -> Array[String]:
	var out: Array[String] = []
	var where := "linepack '%s'" % id
	if label.strip_edges().is_empty():
		out.append("%s: the label is empty" % where)
	if fragments.is_empty():
		out.append("%s: has no fragments" % where)
	if fragments.size() > MAX_FRAGMENTS:
		out.append("%s: has more than %d fragments" % [where, MAX_FRAGMENTS])
	var seen: Dictionary = {}
	var gags: Dictionary = {}
	var id_regex := _ids()
	for fragment in fragments:
		var fid := String(fragment.get("id", ""))
		var here := "%s fragment '%s'" % [where, fid]
		if id_regex.search(fid) == null or fid == LABEL_FIELD:
			out.append("%s: the id is not allowed" % here)
			continue
		if seen.has(fid):
			out.append("%s: the id is used twice" % here)
		seen[fid] = true
		out.append_array(_fragment_problems(fragment, here, gags))
	for gag: String in gags:
		var stages: Array = gags[gag]
		stages.sort()
		for i in stages.size():
			if int(stages[i]) != i:
				out.append(
					"%s: gag '%s' must have the stages 0, 1, 2 ... with none missing" % [where, gag]
				)
				break
	out.sort()
	return out


## The pack's text fields for the localization catalogue: field -> source text.
func texts() -> Dictionary:
	var out: Dictionary = {LABEL_FIELD: label}
	for fragment in fragments:
		out[String(fragment.get("id", ""))] = String(fragment.get("text", ""))
	return out


## The storylets the fragments wait for, as registry references.
func references() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fragment in fragments:
		var event := String(fragment.get("event", ""))
		if not event.is_empty():
			out.append(
				{
					"kind": HllContent.KIND_STORYLET,
					"id": StringName(event),
					"field": String(fragment.get("id", ""))
				}
			)
	return out


## The placeholder names in a text, in order, without repeats.
static func slots_in(text: String) -> Array[String]:
	var out: Array[String] = []
	if _slot_regex == null:
		_slot_regex = RegEx.create_from_string("\\{([^{}]*)\\}")
	for found in _slot_regex.search_all(text):
		var name := found.get_string(1)
		if not out.has(name):
			out.append(name)
	return out


static func _fragment_problems(
	fragment: Dictionary, here: String, gags: Dictionary
) -> Array[String]:
	var out: Array[String] = []
	for field: Variant in fragment:
		if not FIELDS.has(String(field)):
			out.append("%s: unknown field '%s'" % [here, field])
	var role := String(fragment.get("role", ""))
	if not ROLES.has(role):
		out.append("%s: role '%s' is not known" % [here, role])
	if not TONES.has(String(fragment.get("tone", ""))):
		out.append("%s: tone '%s' is not known" % [here, fragment.get("tone", "")])
	var text := String(fragment.get("text", ""))
	if text.strip_edges().is_empty() or text.length() > MAX_TEXT:
		out.append("%s: the text is empty or longer than %d" % [here, MAX_TEXT])
	var names := slots_in(text)
	if role == ROLE_SLOT:
		if not names.is_empty() or text.contains("{") or text.contains("}"):
			out.append("%s: a slot word cannot hold placeholders" % here)
		if not SLOTS.has(String(fragment.get("slot", ""))):
			out.append("%s: slot '%s' is not known" % [here, fragment.get("slot", "")])
	else:
		for name in names:
			if not SLOTS.has(name) and not NUMBERS.has(name):
				out.append("%s: placeholder {%s} is not known" % [here, name])
		if fragment.has("slot") or fragment.has("key"):
			out.append("%s: only a slot word has `slot` and `key`" % here)
		var rest := text
		for name in names:
			rest = rest.replace("{%s}" % name, "")
		if rest.contains("{") or rest.contains("}"):
			out.append("%s: braces do not match" % here)
	out.append_array(_binding_problems(fragment, here, role, gags))
	return out


static func _binding_problems(
	fragment: Dictionary, here: String, role: String, gags: Dictionary
) -> Array[String]:
	var out: Array[String] = []
	var id_regex := _ids()
	for field in ["topic", "key", "event", "gag"]:
		if fragment.has(field) and id_regex.search(String(fragment[field])) == null:
			out.append("%s: %s is not lower snake case" % [here, field])
	if fragment.has("topic") and role == ROLE_SLOT:
		out.append("%s: a slot word has no topic" % here)
	if fragment.has("gag"):
		var stage: Variant = fragment.get("stage")
		if role != ROLE_CORE:
			out.append("%s: only a core fragment can be a gag step" % here)
		if not (stage is int) or int(stage) < 0 or int(stage) > 9:
			out.append("%s: a gag needs a stage from 0 to 9" % here)
		else:
			var steps: Array = gags.get(String(fragment["gag"]), [])
			steps.append(int(stage))
			gags[String(fragment["gag"])] = steps
	elif fragment.has("stage"):
		out.append("%s: stage needs a gag" % here)
	if fragment.has("event") and role != ROLE_CORE and role != ROLE_SLOT:
		out.append("%s: only a core fragment or slot word can wait for an event" % here)
	return out


static func _ids() -> RegEx:
	if _id_regex == null:
		_id_regex = RegEx.create_from_string(ID_PATTERN)
	return _id_regex
