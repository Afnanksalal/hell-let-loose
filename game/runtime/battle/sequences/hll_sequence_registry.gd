class_name HllSequenceRegistry
extends RefCounted
## The table of sequence kinds. A kind is a factory that makes a fresh `HllFightSequence`
## of an id. The battle engine, the host check and the bosses (W2) all go through it, so a
## new kind needs one `register` call and nothing else.
##
## Each kind also lists the move kinds it suits (`affinity`), which is how the director
## picks one for a move.

## Which move kinds (HllMove.Kind: ATTACK 0, HEAL 1, BUFF 2, DEBUFF 3) a built-in kind suits.
const BUILT_IN_AFFINITY: Dictionary = {
	&"rhythm": [0, 1, 2, 3],
	&"mash": [0],
	&"throw": [0, 3],
	&"dodge": [3],
	&"needle": [0, 1, 3],
	&"simon": [1, 2],
	&"chord": [0, 2],
	&"crawl": [2, 1],
}
const ID_PATTERN: String = "^[a-z][a-z0-9_]{1,23}$"
const MAX_KINDS: int = 64

static var _factories: Dictionary = {}
static var _affinity: Dictionary = {}


## Makes a fresh sequence of `kind`, or null for an unknown id.
static func create(kind: StringName) -> HllFightSequence:
	_ensure()
	if not _factories.has(kind):
		return null
	var made: HllFightSequence = (_factories[kind] as Callable).call()
	return made


static func has(kind: StringName) -> bool:
	_ensure()
	return _factories.has(kind)


## Every kind id, sorted.
static func kinds() -> Array[StringName]:
	_ensure()
	var out: Array[StringName] = []
	for kind: StringName in _factories:
		out.append(kind)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## The kinds that suit a move kind, sorted. Never empty for a known move kind.
static func kinds_for(move_kind: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for kind in kinds():
		if (_affinity[kind] as Array).has(move_kind):
			out.append(kind)
	return out


## Adds a kind. `factory` is `func() -> HllFightSequence`. Returns "" or why it was refused:
## a bad id, a taken id, a factory that does not make a sequence of that id.
static func register(kind: StringName, factory: Callable, move_kinds: Array = [0]) -> String:
	_ensure()
	if not HllSchema.validate(String(kind), {"type": "string", "pattern": ID_PATTERN}).is_empty():
		return "kind id must be lower snake case"
	if _factories.has(kind):
		return "kind '%s' is already registered" % kind
	if _factories.size() >= MAX_KINDS:
		return "too many kinds"
	if not factory.is_valid():
		return "the factory is not callable"
	var probe: Variant = factory.call()
	if not probe is HllFightSequence or (probe as HllFightSequence).id != kind:
		return "the factory must make a sequence with id '%s'" % kind
	_factories[kind] = factory
	_affinity[kind] = move_kinds.duplicate()
	return ""


## Removes a kind added by `register`. Built-in kinds stay. Returns whether it was removed.
static func unregister(kind: StringName) -> bool:
	_ensure()
	if BUILT_IN_AFFINITY.has(kind) or not _factories.has(kind):
		return false
	_factories.erase(kind)
	_affinity.erase(kind)
	return true


static func _ensure() -> void:
	if not _factories.is_empty():
		return
	_factories = {
		&"rhythm": func() -> HllFightSequence: return HllRhythmSequence.new(),
		&"mash": func() -> HllFightSequence: return HllMashSequence.new(),
		&"throw": func() -> HllFightSequence: return HllThrowSequence.new(),
		&"dodge": func() -> HllFightSequence: return HllDodgeSequence.new(),
		&"needle": func() -> HllFightSequence: return HllNeedleSequence.new(),
		&"simon": func() -> HllFightSequence: return HllSimonSequence.new(),
		&"chord": func() -> HllFightSequence: return HllChordSequence.new(),
		&"crawl": func() -> HllFightSequence: return HllCrawlSequence.new(),
	}
	_affinity = BUILT_IN_AFFINITY.duplicate(true)
