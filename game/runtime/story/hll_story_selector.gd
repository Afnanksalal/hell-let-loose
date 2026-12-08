class_name HllStorySelector
extends RefCounted
## Host-side storylet selection. Filters by phase, conditions and `once`, keeps
## the highest priority tier, then picks by weight with a seeded RNG so a run
## replays exactly.

const JOURNAL_STORYLET := &"storylet"
const JOURNAL_CHOICE := &"choice"

var storylets: Array[HllStorylet] = []


## Builds the selector from every storylet of a registry, in id order, so the
## result does not depend on file order.
static func from_registry(registry: HllRegistry) -> HllStorySelector:
	var selector := HllStorySelector.new()
	for id in registry.ids(HllContent.KIND_STORYLET):
		selector.add(registry.get_resource(HllContent.KIND_STORYLET, id) as HllStorylet)
	return selector


## Reads the storylets of one folder through a registry. Content problems are
## not hidden: `HllContent.check` reports them (the smoke test fails on them).
static func load_dir(path: String) -> HllStorySelector:
	var registry := HllContent.declare()
	registry.scan_dir(HllContent.KIND_STORYLET, path)
	return from_registry(registry)


func add(storylet: HllStorylet) -> void:
	storylets.append(storylet)


func find(id: StringName) -> HllStorylet:
	for s in storylets:
		if s.id == id:
			return s
	return null


func has_fired(state: CampaignState, id: StringName) -> bool:
	for entry in state.journal:
		if entry.get("kind") == JOURNAL_STORYLET and entry.get("id") == id:
			return true
	return false


## Eligible storylets for the phase, highest priority first (ties by id).
func eligible(state: CampaignState, phase: Phase.Id) -> Array[HllStorylet]:
	var out: Array[HllStorylet] = []
	for s in storylets:
		if s.phase != phase or not s.conditions_met(state):
			continue
		if s.once and has_fired(state, s.id):
			continue
		out.append(s)
	out.sort_custom(
		func(a: HllStorylet, b: HllStorylet) -> bool:
			if a.priority != b.priority:
				return a.priority > b.priority
			return String(a.id) < String(b.id)
	)
	return out


## Picks one storylet from the top priority tier. Does not change state.
## Seed: rng_seed + day_index, mixed with the phase and journal length so two
## draws in one day do not repeat the same roll.
## void lists storylets that must not be picked (a rerolled scene), and salt changes the
## roll so a reroll draws again.
func pick(
	state: CampaignState, phase: Phase.Id, avoid: Array[StringName] = [], salt: int = 0
) -> HllStorylet:
	var pool: Array[HllStorylet] = []
	for s in eligible(state, phase):
		if not avoid.has(s.id):
			pool.append(s)
	if pool.is_empty():
		return null
	var top := pool[0].priority
	var tier: Array[HllStorylet] = []
	var total := 0.0
	for s in pool:
		if s.priority != top:
			break
		tier.append(s)
		total += maxf(s.weight, 0.0)
	if total <= 0.0:
		return tier[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = (
		state.rng_seed
		+ state.day_index
		+ int(phase) * 7919
		+ state.journal.size() * 104729
		+ salt * 15485863
	)
	var roll := rng.randf() * total
	for s in tier:
		roll -= maxf(s.weight, 0.0)
		if roll < 0.0:
			return s
	return tier[tier.size() - 1]


## Records that the storylet fired (this is what `once` reads).
func fire(state: CampaignState, storylet: HllStorylet) -> void:
	state.log_event(JOURNAL_STORYLET, storylet.id, {"phase": int(storylet.phase)})


## Pick and fire in one step. Returns null when nothing is eligible.
func begin(state: CampaignState, phase: Phase.Id) -> HllStorylet:
	var s := pick(state, phase)
	if s != null:
		fire(state, s)
	return s


## The indexes of the choices the state allows, in authored order.
func visible_choices(state: CampaignState, storylet: HllStorylet) -> Array[int]:
	var out: Array[int] = []
	for i in storylet.choices.size():
		if HllStorylet.choice_visible(storylet.choices[i], state):
			out.append(i)
	return out


## True when `index` names a choice the state currently offers.
func choice_available(state: CampaignState, storylet: HllStorylet, index: int) -> bool:
	return (
		index >= 0
		and index < storylet.choices.size()
		and HllStorylet.choice_visible(storylet.choices[index], state)
	)


## Applies a choice, logs it, returns the follow-up id (or &""). A choice that does
## not exist or is hidden by its conditions changes nothing.
func apply_choice(state: CampaignState, storylet: HllStorylet, index: int) -> StringName:
	if not choice_available(state, storylet, index):
		return &""
	var choice: Dictionary = storylet.choices[index]
	HllStorylet.apply_effects(choice.get("effects", []), state)
	state.log_event(
		JOURNAL_CHOICE, storylet.id, {"index": index, "label": String(choice.get("label", ""))}
	)
	return StringName(choice.get("follow_up", ""))
