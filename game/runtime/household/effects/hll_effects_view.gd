class_name HllEffectsView
extends RefCounted
## What a baby's states add up to (D131, D134): the states in force, including the combo
## states formed by two held parts, the skills they lend, their change to hp and their
## household modifiers. Pure functions of a baby's held states and the catalogue.

## Most skills the effects lend for one night, so the move menu stays readable.
const MAX_SKILLS: int = 2
const HP_LIMIT: int = 40
const NOISE_RANGE: Vector2 = Vector2(0.25, 3.0)
const SUSPICION_RANGE: Vector2 = Vector2(0.5, 2.0)
const CRY_RANGE: Vector2 = Vector2(0.5, 3.0)
const DRAIN_LIMIT: float = 0.5


## One state in force: the definition, its level and the nights it has left.
class Effective:
	extends RefCounted
	var state: HllEffectState
	var level: int = 1
	var nights: int = 1
	## True for a combo state, which no rule gives and which lasts as long as its parts.
	var combo: bool = false
	## The rule that gave it (empty for a combo).
	var cause: StringName = &""
	var amount: float = 0.0
	## True when a combo state took this state's skills.
	var fused: bool = false


## Every state in force, in the order gained, with combo states after them.
static func effective(
	catalogue: HllEffectsCatalogue, held: HllEffectsData.Held
) -> Array[Effective]:
	var out: Array[Effective] = []
	for id in held.order:
		var entry: HllEffectsData.Entry = held.entries[id]
		var item := Effective.new()
		item.state = catalogue.state(id)
		item.level = entry.level
		item.nights = entry.nights
		item.cause = entry.cause
		item.amount = entry.amount
		out.append(item)
	for combo in catalogue.combos():
		var first := held.entries.get(combo.fuses[0]) as HllEffectsData.Entry
		var second := held.entries.get(combo.fuses[1]) as HllEffectsData.Entry
		if first == null or second == null:
			continue
		var fused := Effective.new()
		fused.state = combo
		fused.combo = true
		fused.level = mini(mini(first.level, second.level), combo.max_level)
		fused.nights = mini(first.nights, second.nights)
		out.append(fused)
		if combo.skills.is_empty():
			continue
		for part in out:
			if not part.combo and combo.fuses.has(part.state.id):
				part.fused = true
	return out


## The moves lent for the night, at most `MAX_SKILLS`: each state lends one move, the tier
## its level earns (the first move at level 1, the second at level 2 and so on, the last
## one for any higher level). States are taken by highest level, then longest left, then by
## id. A state whose skill a combo took lends none of its own.
static func skills(items: Array[Effective]) -> Array[StringName]:
	var ranked: Array[Effective] = []
	for item in items:
		if item.fused or item.state.skills.is_empty():
			continue
		if item.level >= item.state.skill_min_level:
			ranked.append(item)
	ranked.sort_custom(_before)
	var out: Array[StringName] = []
	for item in ranked:
		var move_id := skill_of(item)
		if out.size() < MAX_SKILLS and not out.has(move_id):
			out.append(move_id)
	return out


## The move a state lends at its level.
static func skill_of(item: Effective) -> StringName:
	var tiers := item.state.skills
	return tiers[clampi(item.level, 1, tiers.size()) - 1]


## The change to maximum hp, kept within a sane range.
static func hp_delta(items: Array[Effective]) -> int:
	var total := 0
	for item in items:
		total += item.state.hp_per_level * item.level
	return clampi(total, -HP_LIMIT, HP_LIMIT)


## The household modifiers: `noise`, `suspicion` and `cry` multipliers (1.0 is ordinary) and
## the extra drain per minute of each need.
static func modifiers(items: Array[Effective]) -> Dictionary:
	var noise := 0.0
	var suspicion := 0.0
	var cry := 0.0
	var drain: Dictionary = {&"hunger": 0.0, &"rest": 0.0, &"comfort": 0.0}
	for item in items:
		noise += item.state.noise_per_level * item.level
		suspicion += item.state.suspicion_per_level * item.level
		cry += item.state.cry_per_level * item.level
		for need: StringName in drain:
			drain[need] += item.state.drain_of(need) * item.level
	for need: StringName in drain:
		drain[need] = clampf(drain[need], -DRAIN_LIMIT, DRAIN_LIMIT)
	return {
		"noise": clampf(1.0 + noise, NOISE_RANGE.x, NOISE_RANGE.y),
		"suspicion": clampf(1.0 + suspicion, SUSPICION_RANGE.x, SUSPICION_RANGE.y),
		"cry": clampf(1.0 + cry, CRY_RANGE.x, CRY_RANGE.y),
		"drain": drain,
	}


## The screen's view of the states in force. Each: {id, name, icon, level, nights, combo,
## effect, cost, counter, skill, fused, cause}. `skill` is the move the state lends at its
## level; `fused` says a combo took it.
static func describe(catalogue: HllEffectsCatalogue, items: Array[Effective]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in items:
		var rule := catalogue.rule(item.cause)
		(
			out
			. append(
				{
					"id": item.state.id,
					"name": item.state.display_name,
					"icon": item.state.icon_text,
					"level": item.level,
					"nights": item.nights,
					"combo": item.combo,
					"effect": item.state.effect_text,
					"cost": item.state.cost_text,
					"counter": item.state.counter_text,
					"skill": skill_of(item) if not item.state.skills.is_empty() else &"",
					"fused": item.fused,
					"cause": rule.explain(item.amount) if rule != null else "",
				}
			)
		)
	return out


static func _before(a: Effective, b: Effective) -> bool:
	if a.level != b.level:
		return a.level > b.level
	if a.nights != b.nights:
		return a.nights > b.nights
	return String(a.state.id) < String(b.state.id)
