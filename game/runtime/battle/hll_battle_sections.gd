class_name HllBattleSections
extends RefCounted
## The campaign sections of the battle wiring (D203): `sequences` (what fight patterns the save
## has played), `bosses` (how the party fared against each boss, what it used, what it has
## unlocked) and `effects` (the babies' body states and the day's tally).
##
## They arrived with save version 5. This class is the only place that knows them as a group, so
## the save codec, the checkpoint and the replicated `arena` domain each add one line for it
## and nothing else:
## - the codec asks `schema_fields` and `required_names`, and its v4 to v5 step calls
##   `add_defaults`;
## - `HllSave` reads a loaded payload with `from_payload` and writes with `put_in`;
## - the host replicates `state()` in the `arena` domain, and a checkpoint holds the same data.
##
## A section that is damaged (it fails its schema) is replaced by its default, so a bad file
## never blocks a game: the party only meets fresh patterns and a fresh boss history.

const DOMAIN: StringName = &"arena"
const SEQUENCES: StringName = &"sequences"
const BOSSES: StringName = &"bosses"
const EFFECTS: StringName = &"effects"
const NAMES: Array[StringName] = [SEQUENCES, BOSSES, EFFECTS]

var sequences: HllSequenceHistory = HllSequenceHistory.new()
var bosses: HllBossMemory = HllBossMemory.new()
## The `effects` section as plain data. The live `HllEffects` of the household is the truth
## while a game runs; `capture_effects` copies it here before a save or a replication.
var effects: Dictionary = HllEffectsData.default_section()


# --- the save format ---------------------------------------------------------------------


## The campaign schema fields of the three sections.
static func schema_fields() -> Dictionary:
	return {
		String(SEQUENCES): HllSequenceHistory.schema(),
		String(BOSSES): HllBossMemory.SCHEMA,
		String(EFFECTS): HllEffectsData.schema(),
	}


## The names a version 5 campaign payload must hold.
static func required_names() -> Array[String]:
	var out: Array[String] = []
	for name in NAMES:
		out.append(String(name))
	return out


## The three sections of a game that has not started, as plain data.
static func defaults() -> Dictionary:
	return {
		String(SEQUENCES): HllSequenceHistory.default_section(),
		String(BOSSES): HllBossMemory.default().to_dict(),
		String(EFFECTS): HllEffectsData.default_section(),
	}


## The version 4 to 5 step for these sections: an older save has played no sequence, met no
## boss and held no body state, so it gets the defaults. Everything it already holds is
## untouched, and a payload that already has a section keeps it.
static func add_defaults(payload: Dictionary) -> Dictionary:
	var fresh := defaults()
	for name: String in fresh:
		if not payload.has(name):
			payload[name] = fresh[name]
	return payload


## The battle sections of the next generation (D205): the world remembers what was played and
## met, so `sequences` and `bosses` carry over; body states belong to the old babies, so `effects`
## starts fresh. `old` is the finished generation's payload.
static func inherit(old: Dictionary) -> Dictionary:
	var fresh := defaults()
	var out: Dictionary = {}
	for name: String in [String(SEQUENCES), String(BOSSES)]:
		out[name] = old[name] if old.has(name) else fresh[name]
	out[String(EFFECTS)] = fresh[String(EFFECTS)]
	return out


## The sections of a payload that passed the campaign schema. A damaged one is replaced by its
## default; `problems` (when given) gets one line for each.
static func from_payload(payload: Dictionary, problems: Array = []) -> HllBattleSections:
	var out := HllBattleSections.new()
	var history := HllSequenceHistory.from_dict(payload.get(String(SEQUENCES)), problems)
	out.sequences = history
	var kept := HllBossMemory.from_dict(payload.get(String(BOSSES)))
	if kept == null:
		problems.append("the bosses section is damaged")
	else:
		out.bosses = kept
	var body: Variant = payload.get(String(EFFECTS))
	var why := HllSchema.validate(body, HllEffectsData.schema())
	if why.is_empty():
		out.effects = (body as Dictionary).duplicate(true)
	else:
		problems.append("the effects section is damaged: %s" % why)
	return out


## Writes the three sections into a campaign payload.
func put_in(payload: Dictionary) -> void:
	payload[String(SEQUENCES)] = sequences.to_dict()
	payload[String(BOSSES)] = bosses.to_dict()
	payload[String(EFFECTS)] = effects.duplicate(true)


# --- the household's body states ----------------------------------------------------------


## Turns body states on for `engine` and restores the saved ones. A section that does not fit
## these babies leaves a fresh one and says why. Returns "" or the problem.
func attach_effects(engine: HllHouseholdEngine) -> String:
	var problem := engine.enable_effects()
	if not problem.is_empty():
		return problem
	if (effects["actors"] as Dictionary).is_empty():
		return ""  # nothing was saved yet: the fresh body states stand
	var saved_problem := engine.effects.restore(effects, engine.babies())
	if not saved_problem.is_empty():
		effects = engine.effects.to_dict()
		return saved_problem
	return ""


## Copies the live body states into the section, so the next save or replication has them.
func capture_effects(engine: HllHouseholdEngine) -> void:
	if engine != null and engine.effects != null:
		effects = engine.effects.to_dict()


# --- replication and checkpoints ----------------------------------------------------------


## What a replicated or checkpointed `arena` section looks like.
static func state_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": required_names(),
		"fields": schema_fields(),
	}


## The three sections as plain data: what the host replicates and a checkpoint holds.
func state() -> Dictionary:
	var out: Dictionary = {}
	put_in(out)
	return HllSaveCodec.plain_data(out)


## The sections of replicated or checkpointed data. Data that does not fit gives the defaults.
static func from_state(data: Variant) -> HllBattleSections:
	if data is Dictionary and HllSchema.validate(data, state_spec()).is_empty():
		return from_payload(data as Dictionary)
	return HllBattleSections.new()


static func empty_state() -> Dictionary:
	return defaults()


## Declares the replicated domain on this peer. The host passes `provider` (a
## `func() -> Dictionary` giving `state()`); a client passes none and accepts what fits.
static func declare(net: HllNet, provider: Callable = Callable()) -> String:
	return net.replication.declare(DOMAIN, _check_state, provider)


static func _check_state(data: Dictionary) -> String:
	return HllSchema.validate(data, state_spec())
