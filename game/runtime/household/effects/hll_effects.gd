class_name HllEffects
extends RefCounted
## Daily activity to body states to battle skills (D130 to D139).
##
## What a baby does in the day is counted (`record`, `record_verb`). At sunset the day is
## settled (`settle`): the rules read the tally and give body states, which bring battle
## skills and household modifiers for their nights. Counterplay is done with more activities
## (`record` cures a state that lists it) or by what the household reports (`reset_on`). A
## night that is played spends a night of every state (`night_passed`).
##
## Pure and deterministic: dice come from the seed, the day and the number of settles, never
## from a clock or the global generator. A refused call changes nothing. The saved form is
## the campaign section `effects` (`to_dict`, `restore`).

## Most times one call may count the same activity.
const MAX_TIMES: int = 20

var catalogue: HllEffectsCatalogue
var data: HllEffectsData = HllEffectsData.new()


func _init(p_catalogue: HllEffectsCatalogue = null) -> void:
	catalogue = p_catalogue if p_catalogue != null else HllEffectsCatalogue.shared()


## Effects built from a saved section, or null when the section does not fit. `expected`
## names the babies it must belong to.
static func from_dict(
	saved: Variant, p_catalogue: HllEffectsCatalogue = null, expected: Array[StringName] = []
) -> HllEffects:
	var out := HllEffects.new(p_catalogue)
	return out if out.restore(saved, expected).is_empty() else null


# --- babies -----------------------------------------------------------------------


## Adds a baby. Returns "" or the reason it was refused.
func add_actor(actor: StringName) -> String:
	if not RegEx.create_from_string(HllEffectsData.ID_PATTERN).search(String(actor)):
		return "a baby id is lower snake case"
	if data.actors.has(actor):
		return ""
	if data.actors.size() >= HllEffectsData.MAX_ACTORS:
		return "a household has at most %d babies" % HllEffectsData.MAX_ACTORS
	data.actors[actor] = HllEffectsData.Held.new()
	return ""


func remove_actor(actor: StringName) -> void:
	data.actors.erase(actor)


func has_actor(actor: StringName) -> bool:
	return data.actors.has(actor)


## The babies, sorted.
func actors() -> Array[StringName]:
	return HllEffectsCatalogue.sorted_ids(data.actors.keys())


# --- the day ----------------------------------------------------------------------


## Counts `times` occurrences of an activity for a baby, and applies any cure it brings.
func record(actor: StringName, activity_id: StringName, times: int = 1) -> HllEffectsResult:
	var def := catalogue.activity(activity_id)
	if not data.actors.has(actor):
		return HllEffectsResult.refuse("unknown baby")
	if def == null:
		return HllEffectsResult.refuse("unknown activity")
	if times < 1 or times > MAX_TIMES:
		return HllEffectsResult.refuse("times must be 1 to %d" % MAX_TIMES)
	var held: HllEffectsData.Held = data.actors[actor]
	var total: float = held.tally.get(activity_id, 0.0) + def.amount * float(times)
	if not held.tally.has(activity_id) and held.tally.size() >= HllEffectsData.MAX_TALLY:
		return HllEffectsResult.refuse("too many different activities")
	held.tally[activity_id] = minf(total, minf(def.daily_cap, HllEffectsData.MAX_AMOUNT))
	var result := HllEffectsResult.new()
	_cure(actor, held, activity_id, result.events)
	return result


## Counts what a household verb (with the kind of item it involved) means for a baby. A verb
## that counts as nothing is not a problem; it is simply not an activity.
func record_verb(actor: StringName, verb: StringName, item_kind: StringName) -> HllEffectsResult:
	if not data.actors.has(actor):
		return HllEffectsResult.refuse("unknown baby")
	var result := HllEffectsResult.new()
	for def in catalogue.activities_for(verb, item_kind):
		var one := record(actor, def.id, 1)
		result.events.append_array(one.events)
	return result


# --- the night --------------------------------------------------------------------


## Settles the day for every baby: the tally becomes states, and the tally starts again.
## `seed_value` is the household seed and `day` the day just played.
func settle(seed_value: int, day: int) -> HllEffectsResult:
	var result := HllEffectsResult.new()
	data.settles += 1
	for actor in actors():
		var held: HllEffectsData.Held = data.actors[actor]
		var rng := HllBattleRng.from_seed(_stream_seed(seed_value, day, data.settles, actor))
		var before := _combo_ids(held)
		for plan in HllEffectsSettler.plan(catalogue, actor, held, rng, result.events):
			_gain(actor, held, plan, rng, result.events)
		_announce_combos(actor, held, before, rng, result.events)
		held.tally.clear()
	return result


## A night was played: every state spends one. Returns `effect_used` and `effect_expired`.
func night_passed() -> HllEffectsResult:
	var result := HllEffectsResult.new()
	for actor in actors():
		var held: HllEffectsData.Held = data.actors[actor]
		var rng := HllBattleRng.from_seed(_stream_seed(0, 0, data.settles, actor) ^ 0x51ED)
		for id in held.order.duplicate():
			var entry: HllEffectsData.Entry = held.entries[id]
			entry.nights -= 1
			if entry.nights > 0:
				result.events.append(
					{"type": &"effect_used", "actor": actor, "state": id, "nights": entry.nights}
				)
				continue
			held.drop(id)
			(
				result
				. events
				. append(
					{
						"type": &"effect_expired",
						"actor": actor,
						"state": id,
						"line": _line(HllEffectGrammar.POOL_FADE, actor, id, rng),
					}
				)
			)
	return result


## A household event happened (`caught_sunset`, `detected_return`): states that list it end.
func reset_on(event_id: StringName) -> HllEffectsResult:
	var result := HllEffectsResult.new()
	for actor in actors():
		var held: HllEffectsData.Held = data.actors[actor]
		for id in held.order.duplicate():
			if catalogue.state(id).reset_on.has(event_id):
				held.drop(id)
				result.events.append({"type": &"effect_reset", "actor": actor, "state": id})
	return result


# --- what the players see and what the night uses ---------------------------------


## The states in force for a baby, as the screen shows them (see `HllEffectsView.describe`).
func active(actor: StringName) -> Array[Dictionary]:
	if not data.actors.has(actor):
		return []
	return HllEffectsView.describe(catalogue, _effective(actor))


## Plain sentences saying what each state does, why the baby has it and how to get rid of it.
func explain(actor: StringName) -> Array[String]:
	var out: Array[String] = []
	for item in active(actor):
		var level_text := "level %d" % item["level"]
		var nights: int = item["nights"]
		var left := "%d night%s left" % [nights, "" if nights == 1 else "s"]
		out.append("%s (%s, %s): %s" % [item["name"], level_text, left, item["effect"]])
		if not String(item["cause"]).is_empty():
			out.append("Why: %s" % item["cause"])
		out.append("Cost: %s" % item["cost"])
		out.append("Counterplay: %s" % item["counter"])
	return out


## Rules not yet discovered, as {id, hint}: what to try, not what it gives.
func hints() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rule_id in catalogue.rule_ids():
		if not data.discovered_rules.has(rule_id):
			out.append({"id": rule_id, "hint": catalogue.rule(rule_id).hint})
	return out


## The moves the baby's states lend for the night, at most `HllEffectsView.MAX_SKILLS`.
func skills(actor: StringName) -> Array[StringName]:
	if not data.actors.has(actor):
		return []
	return HllEffectsView.skills(_effective(actor))


## Adds the baby's states to a battle bonus: the change to hp and the lent moves. The bonus
## goes to `HllPowerBook.apply_to`, which hands the seat to the battle engine.
func apply_battle(actor: StringName, bonus: HllPowerBook.Bonus) -> void:
	if not data.actors.has(actor):
		return
	var items := _effective(actor)
	bonus.hp_delta += HllEffectsView.hp_delta(items)
	for move_id in HllEffectsView.skills(items):
		if not bonus.moves.has(move_id):
			bonus.moves.append(move_id)


## The household modifiers of a baby (or, with an empty id, the average of every baby):
## `noise`, `suspicion` and `cry` multipliers and `drain`, the extra drain per minute of
## each need (see `HllEffectsView.modifiers`).
func modifiers(actor: StringName = &"") -> Dictionary:
	if actor != &"":
		if not data.actors.has(actor):
			return HllEffectsView.modifiers(_none())
		return HllEffectsView.modifiers(_effective(actor))
	var names := actors()
	if names.is_empty():
		return HllEffectsView.modifiers(_none())
	var sums: Dictionary = {"noise": 0.0, "suspicion": 0.0, "cry": 0.0}
	for name in names:
		var one := HllEffectsView.modifiers(_effective(name))
		for key: String in sums:
			sums[key] += float(one[key])
	var average: Dictionary = HllEffectsView.modifiers(_none())
	for key: String in sums:
		average[key] = sums[key] / float(names.size())
	return average


# --- saving -----------------------------------------------------------------------


## The campaign section `effects`.
func to_dict() -> Dictionary:
	return data.to_dict()


## Replaces the state from a saved section. `expected` names the babies it must belong to
## (empty to accept the saved ones). Returns "" or the problem; nothing changes on a problem.
func restore(saved: Variant, expected: Array[StringName] = []) -> String:
	return data.restore(saved, catalogue, expected)


# --- internals --------------------------------------------------------------------


func _none() -> Array[HllEffectsView.Effective]:
	return []


func _effective(actor: StringName) -> Array[HllEffectsView.Effective]:
	return HllEffectsView.effective(catalogue, data.actors[actor])


func _gain(
	actor: StringName,
	held: HllEffectsData.Held,
	plan: HllEffectsSettler.Plan,
	rng: HllBattleRng,
	events: Array[Dictionary]
) -> void:
	var def := catalogue.state(plan.state_id)
	held.picks[plan.rule.id] = HllEffectsSettler.remember(
		held.picks.get(plan.rule.id, []), plan.state_id
	)
	if not data.discovered_rules.has(plan.rule.id):
		data.discovered_rules.append(plan.rule.id)
		events.append(
			{"type": &"effect_discovered", "actor": actor, "rule": plan.rule.id, "state": def.id}
		)
	if not data.discovered_states.has(def.id):
		data.discovered_states.append(def.id)
	var entry := held.entries.get(def.id) as HllEffectsData.Entry
	var kind: StringName = &"effect_gained"
	if entry == null:
		if held.order.size() >= HllEffectsData.MAX_ACTIVE:
			events.append(_event(&"effect_ignored", actor, plan, def, null, ""))
			return
		entry = HllEffectsData.Entry.new()
		entry.id = def.id
		entry.level = mini(plan.level, def.max_level)
		entry.nights = def.duration_nights
		held.order.append(def.id)
		held.entries[def.id] = entry
	else:
		kind = _stack(entry, def, plan)
		if kind == &"effect_ignored":
			events.append(_event(kind, actor, plan, def, entry, ""))
			return
	entry.cause = plan.rule.id
	entry.amount = plan.amount
	var line := HllEffectsNarrator.gain_line(
		catalogue, def, HllEffectsNarrator.baby_name(actor), data.seen, rng
	)
	events.append(_event(kind, actor, plan, def, entry, line))


## Applies the state's stacking rule to a state the baby already holds. Returns the event.
func _stack(
	entry: HllEffectsData.Entry, def: HllEffectState, plan: HllEffectsSettler.Plan
) -> StringName:
	match def.stacking:
		HllEffectState.Stacking.INTENSIFY:
			entry.level = mini(entry.level + 1, def.max_level)
			entry.nights = maxi(entry.nights, def.duration_nights)
			return &"effect_intensified"
		HllEffectState.Stacking.REFRESH:
			entry.level = maxi(entry.level, mini(plan.level, def.max_level))
			entry.nights = maxi(entry.nights, def.duration_nights)
			return &"effect_refreshed"
		HllEffectState.Stacking.EXTEND:
			entry.nights = mini(entry.nights + def.duration_nights, def.max_nights)
			return &"effect_extended"
	return &"effect_ignored"


func _event(
	type: StringName,
	actor: StringName,
	plan: HllEffectsSettler.Plan,
	def: HllEffectState,
	entry: HllEffectsData.Entry,
	line: String
) -> Dictionary:
	return {
		"type": type,
		"actor": actor,
		"state": def.id,
		"level": entry.level if entry != null else plan.level,
		"nights": entry.nights if entry != null else 0,
		"rule": plan.rule.id,
		"line": line,
	}


func _cure(
	actor: StringName, held: HllEffectsData.Held, activity_id: StringName, events: Array[Dictionary]
) -> void:
	var rng := HllBattleRng.from_seed(_stream_seed(held.order.size(), data.settles, 7, actor))
	for id in held.order.duplicate():
		var def := catalogue.state(id)
		if not def.cures.has(activity_id):
			continue
		var entry: HllEffectsData.Entry = held.entries[id]
		var gone := def.cure_nights <= 0 or entry.nights <= def.cure_nights
		if gone:
			held.drop(id)
		else:
			entry.nights -= def.cure_nights
		(
			events
			. append(
				{
					"type": &"effect_cured" if gone else &"effect_eased",
					"actor": actor,
					"state": id,
					"by": activity_id,
					"line": _line(HllEffectGrammar.POOL_CURE, actor, id, rng),
				}
			)
		)


func _line(
	pool_id: StringName, actor: StringName, state_id: StringName, rng: HllBattleRng
) -> String:
	return HllEffectsNarrator.state_line(
		catalogue,
		pool_id,
		catalogue.state(state_id),
		HllEffectsNarrator.baby_name(actor),
		data.seen,
		rng
	)


func _combo_ids(held: HllEffectsData.Held) -> Array[StringName]:
	var out: Array[StringName] = []
	for item in HllEffectsView.effective(catalogue, held):
		if item.combo:
			out.append(item.state.id)
	return out


func _announce_combos(
	actor: StringName,
	held: HllEffectsData.Held,
	before: Array[StringName],
	rng: HllBattleRng,
	events: Array[Dictionary]
) -> void:
	for item in HllEffectsView.effective(catalogue, held):
		if not item.combo or before.has(item.state.id):
			continue
		if not data.discovered_states.has(item.state.id):
			data.discovered_states.append(item.state.id)
		(
			events
			. append(
				{
					"type": &"effect_combo",
					"actor": actor,
					"state": item.state.id,
					"level": item.level,
					"line": _line(HllEffectGrammar.POOL_COMBO, actor, item.state.id, rng),
				}
			)
		)


static func _stream_seed(seed_value: int, day: int, settles: int, actor: StringName) -> int:
	var hashed: int = 2166136261
	for byte in String(actor).to_utf8_buffer():
		hashed = ((hashed ^ byte) * 16777619) & 0xFFFFFFFF
	return int(HllHouseRoll.roll(seed_value, day, settles, hashed) * 4294967296.0)
