class_name HllEffectsNarrator
extends RefCounted
## Builds the narration for the effects from parts (D136): an opener, the state's own line
## and a closer, each taken from a pool that is used up before any entry repeats. What has
## been told is kept in the save, so a long game does not repeat itself either.


## The index of the next entry of a pool of `size`: one not yet told in this round, chosen
## with `rng`. Once every entry has been told a new round starts, and its first entry is never
## the one told last. A round is therefore a full shuffle of the pool.
static func pick(key: String, size: int, seen: Dictionary[String, Array], rng: HllBattleRng) -> int:
	if size <= 0:
		return -1
	var told: Array = seen.get(key, [])
	var avoid := -1
	if told.size() >= size:
		avoid = told.back()
		told = []
	var open: Array[int] = []
	for i in size:
		if not told.has(i) and i != avoid:
			open.append(i)
	if open.is_empty():
		open.append(0)
	var index: int = open[rng.range_int(0, open.size() - 1)]
	told.append(index)
	seen[key] = told
	return index


## One entry of a grammar pool, or "" when there is no grammar or the pool is empty.
static func part(
	grammar: HllEffectGrammar,
	pool_id: StringName,
	seen: Dictionary[String, Array],
	rng: HllBattleRng
) -> String:
	if grammar == null:
		return ""
	var entries := grammar.pool(pool_id)
	var index := pick("g.%s" % pool_id, entries.size(), seen, rng)
	return entries[index] if index >= 0 else ""


## The line announcing a new state: opener, the state's own line, closer.
static func gain_line(
	catalogue: HllEffectsCatalogue,
	state: HllEffectState,
	baby: String,
	seen: Dictionary[String, Array],
	rng: HllBattleRng
) -> String:
	var own_index := pick("s.%s" % state.id, state.gain_lines.size(), seen, rng)
	var own := state.gain_lines[own_index] if own_index >= 0 else state.display_name
	var parts: Array[String] = [
		part(catalogue.grammar, HllEffectGrammar.POOL_OPENER, seen, rng),
		own,
		part(catalogue.grammar, HllEffectGrammar.POOL_CLOSER, seen, rng),
	]
	return _fill(
		" ".join(parts.filter(func(text: String) -> bool: return not text.is_empty())), baby, state
	)


## A line from one of the pools that name a state (`combo`, `cure`, `fade`).
static func state_line(
	catalogue: HllEffectsCatalogue,
	pool_id: StringName,
	state: HllEffectState,
	baby: String,
	seen: Dictionary[String, Array],
	rng: HllBattleRng
) -> String:
	return _fill(part(catalogue.grammar, pool_id, seen, rng), baby, state)


## The name a baby id is shown under: `baby_1` becomes "Baby 1".
static func baby_name(actor: StringName) -> String:
	return String(actor).capitalize()


static func _fill(text: String, baby: String, state: HllEffectState) -> String:
	return text.replace("{baby}", baby).replace("{state}", state.display_name).replace(
		"{combo}", state.display_name
	)
