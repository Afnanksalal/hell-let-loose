class_name HllEnemyGenerator
extends RefCounted
## Builds minions and boss variants from parts: a body, a trait, an ability, a weakness
## and a quirk. For each request it draws several candidate monsters from a seed and
## keeps the one the novelty history has seen least, then marks it, so two requests
## rarely give the same monster. A part gated behind a discovery is used only once the
## unlock list says it is open.
##
## The same seed, history and unlock list always give the same monster.

const NOVELTY_PART: StringName = &"enemy_part"
const NOVELTY_COMBO: StringName = &"enemy_combo"
const NOVELTY_BOSS: StringName = &"boss_pick"
const CANDIDATES := 12
## How much a never-seen combination counts against how fresh its single parts are.
const COMBO_WEIGHT := 0.6
const MAX_MINION_HP := 300
const MAX_VARIANT_HP_MULT := 1.5
const MIN_VARIANT_HP_MULT := 0.7
const ID_PREFIX := "gen_"

var registry: HllRegistry = null
var novelty: HllBossNovelty = null
var unlocks: HllBossUnlocks = null


static func create(
	for_novelty: HllBossNovelty, for_unlocks: HllBossUnlocks, for_registry: HllRegistry = null
) -> HllEnemyGenerator:
	var generator := HllEnemyGenerator.new()
	generator.novelty = for_novelty
	generator.unlocks = for_unlocks
	generator.registry = for_registry if for_registry != null else HllContent.shared()
	return generator


## A new minion, or null when the unlocked parts cannot make one. `tier` (1 and up) makes
## it tougher. The monster is a one-phase HllBossDef and fights through HllBossBattle.
func generate_minion(seed_value: int, tier: int = 1) -> HllBossDef:
	var picked := _choose(seed_value, [])
	if picked.is_empty():
		return null
	return _build_minion(picked, maxi(tier, 1))


## A twist for a hand-designed boss, or null when no part is unlocked. The boss keeps
## its phases and mechanic. A candidate whose ability would repeat a move the boss
## already has is not considered.
func generate_variant(boss: HllBossDef, seed_value: int) -> HllBossVariant:
	var taken: Array[StringName] = []
	for move in boss.all_moves():
		taken.append(move.id)
	var picked := _choose(seed_value, taken)
	if picked.is_empty():
		return null
	return _build_variant(boss, picked)


## The boss for a night: among the unlocked bosses, one the party has met least. A
## boss the party has never met goes first. Ties go to the lower id, so it is stable.
func pick_boss(seed_value: int) -> HllBossDef:
	var open := HllBossData.unlocked_boss_ids(unlocks, registry)
	if open.is_empty():
		return null
	var rng := HllBattleRng.from_seed(seed_value)
	var best: StringName = open[0]
	var best_score := -1.0
	for id in open:
		var score := novelty.score(NOVELTY_BOSS, id) + rng.next_float() * 0.001
		if score > best_score:
			best_score = score
			best = id
	novelty.mark(NOVELTY_BOSS, best)
	return HllBossData.boss(best, registry)


## How many different monsters the unlocked parts can make. Zero when a kind has no part
## open, because then no monster can be made at all.
func pool_size() -> int:
	var total := 1
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		total *= _open_parts(kind).size()
	return total


# --- choosing -------------------------------------------------------------------


## Picks the freshest of `CANDIDATES` seeded draws: a part per kind. `skip_moves` are
## ability move ids that may not be used. Returns {kind: part}, or {} when a kind has
## nothing unlocked.
func _choose(seed_value: int, skip_moves: Array[StringName]) -> Dictionary:
	var pools: Dictionary = {}
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		var open: Array[HllBossPart] = []
		for item in _open_parts(kind):
			if kind != HllBossPart.Kind.ABILITY or not skip_moves.has(item.move.id):
				open.append(item)
		if open.is_empty():
			return {}
		pools[kind] = open
	var rng := HllBattleRng.from_seed(seed_value * 17 + 3)
	var best: Dictionary = {}
	var best_score := -1.0
	for _i in CANDIDATES:
		var candidate: Dictionary = {}
		for kind: HllBossPart.Kind in HllBossPart.Kind.values():
			var pool: Array = pools[kind]
			candidate[kind] = pool[rng.range_int(0, pool.size() - 1)]
		var score := _score(candidate)
		if score > best_score + 1e-9:
			best_score = score
			best = candidate
	_mark(best)
	return best


func _score(candidate: Dictionary) -> float:
	var parts := 0.0
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		parts += novelty.score(NOVELTY_PART, (candidate[kind] as HllBossPart).id)
	parts /= float(HllBossPart.Kind.size())
	return (
		(1.0 - COMBO_WEIGHT) * parts
		+ COMBO_WEIGHT * novelty.score(NOVELTY_COMBO, _combo_key(candidate))
	)


func _mark(candidate: Dictionary) -> void:
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		novelty.mark(NOVELTY_PART, (candidate[kind] as HllBossPart).id)
	novelty.mark(NOVELTY_COMBO, _combo_key(candidate))


## A short stable key for the combination, so the history stays small.
func _combo_key(candidate: Dictionary) -> StringName:
	return StringName("c%08x" % (_combo_text(candidate).hash() & 0xFFFFFFFF))


func _combo_text(candidate: Dictionary) -> String:
	var ids: Array[String] = []
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		ids.append(String((candidate[kind] as HllBossPart).id))
	return ".".join(ids)


func _open_parts(kind: HllBossPart.Kind) -> Array[HllBossPart]:
	var out: Array[HllBossPart] = []
	for item in HllBossData.parts_of(kind, registry):
		if unlocks.is_unlocked(item.unlock_id):
			out.append(item)
	return out


# --- building -------------------------------------------------------------------


func _build_minion(picked: Dictionary, tier: int) -> HllBossDef:
	var body := picked[HllBossPart.Kind.BODY] as HllBossPart
	var trait_part := picked[HllBossPart.Kind.TRAIT] as HllBossPart
	var ability := picked[HllBossPart.Kind.ABILITY] as HllBossPart
	var weakness := picked[HllBossPart.Kind.WEAKNESS] as HllBossPart
	var quirk := picked[HllBossPart.Kind.QUIRK] as HllBossPart
	var def := HllBossDef.new()
	def.id = StringName("%s%08x" % [ID_PREFIX, _combo_text(picked).hash() & 0xFFFFFFFF])
	def.display_name = (
		"%s %s the %s"
		% [
			_word(trait_part),
			_word(body),
			_word(quirk),
		]
	)
	def.look = body.look
	def.tier = tier
	def.base_hp = clampi(
		roundi(float(body.hp) * 2.5 * trait_part.hp_mult * (1.0 + 0.25 * float(tier - 1))),
		10,
		MAX_MINION_HP
	)
	def.mechanic = &"plain"
	def.tags = [HllBossBattle.GENERATED_TAG]
	var extra := _scaled_move(ability, trait_part, ability.id, tier)
	def.statuses = [HllBossData.exposed_status()]
	if trait_part.status != null:
		def.statuses.append(trait_part.status)
	def.phases = [_minion_phase(ability, extra, weakness)]
	def.barks = {
		"open": [_part_text(quirk, "bark", quirk.bark)],
		"exposed": [_part_text(trait_part, "bark", trait_part.bark)],
		"hurt": [_part_text(quirk, "bark", quirk.bark)],
		"defeat": [_part_text(body, "bark", body.bark)],
		"victory": [_part_text(quirk, "bark", quirk.bark)],
	}
	def.params = {
		"quirk_effect": String(quirk.effect),
		"quirk_strength": quirk.strength,
		"quirk_bark": _part_text(quirk, "bark", quirk.bark),
		"parts": _part_names(picked),
	}
	return def


func _minion_phase(ability: HllBossPart, extra: HllBossMove, weakness: HllBossPart) -> HllBossPhase:
	var phase := HllBossPhase.new()
	phase.id = &"main"
	phase.display_name = "Skirmish"
	phase.enter_below = 1.0
	phase.weakness = weakness.weakness_move
	phase.weak_combos = _guard_breaking_combos()
	phase.moves = [extra]
	phase.sequence_ids = [ability.sequence_id]
	return phase


func _build_variant(boss: HllBossDef, picked: Dictionary) -> HllBossVariant:
	var trait_part := picked[HllBossPart.Kind.TRAIT] as HllBossPart
	var ability := picked[HllBossPart.Kind.ABILITY] as HllBossPart
	var weakness := picked[HllBossPart.Kind.WEAKNESS] as HllBossPart
	var quirk := picked[HllBossPart.Kind.QUIRK] as HllBossPart
	var variant := HllBossVariant.new()
	variant.key = StringName("v_%s_%s" % [boss.id, _combo_key(picked)])
	variant.display_name = (
		"%s %s" % [_word(trait_part), HllBossData.text(boss.id, "name", boss.display_name)]
	)
	variant.hp_mult = clampf(trait_part.hp_mult, MIN_VARIANT_HP_MULT, MAX_VARIANT_HP_MULT)
	variant.extra_move = _scaled_move(ability, trait_part, ability.id, boss.tier)
	variant.extra_status = trait_part.status
	variant.weakness_move = weakness.weakness_move
	variant.quirk_effect = quirk.effect
	variant.quirk_strength = quirk.strength
	variant.quirk_bark = _part_text(quirk, "bark", quirk.bark)
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		variant.part_ids.append((picked[kind] as HllBossPart).id)
	return variant


## The ability as a boss move with its own copy of the engine move: power scaled by the
## trait and tier, and the trait's status when it has one.
func _scaled_move(
	ability: HllBossPart, trait_part: HllBossPart, move_id: StringName, tier: int
) -> HllBossMove:
	var source := ability.move
	var copy := HllMove.new()
	copy.id = source.id
	copy.display_name = _part_text(ability, "move_name", source.display_name)
	copy.flavor = _part_text(ability, "move_flavor", source.flavor)
	copy.kind = source.kind
	copy.power = maxi(
		1, roundi(float(source.power) * trait_part.power_mult * (1.0 + 0.15 * float(tier - 1)))
	)
	copy.status_id = source.status_id
	copy.status_chance = source.status_chance
	copy.target = source.target
	copy.chart = source.chart
	copy.length_beats = source.length_beats
	if trait_part.status != null:
		copy.status_id = trait_part.status.id
		copy.status_chance = maxf(source.status_chance, 0.5)
	var boss_move := HllBossMove.new()
	boss_move.id = move_id
	boss_move.kind = HllBossMove.Kind.ATTACK
	boss_move.move = copy
	boss_move.telegraph = _part_text(ability, "telegraph", ability.telegraph)
	boss_move.weight = 3
	return boss_move


func _guard_breaking_combos() -> Array[StringName]:
	var out: Array[StringName] = []
	for combo in HllBossData.combo_list(registry):
		if combo.breaks_guard:
			out.append(combo.id)
	return out


func _part_names(picked: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		out.append(String((picked[kind] as HllBossPart).id))
	return out


func _word(item: HllBossPart) -> String:
	return _part_text(item, "word", item.word)


func _part_text(item: HllBossPart, field: String, source: String) -> String:
	return HllBossData.part_text(item, field, source)
