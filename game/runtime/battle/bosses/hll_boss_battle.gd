# gdlint: disable=max-public-methods
# The public methods are the context every boss mechanic and quirk works through. They
# are one small API of one object; splitting them would only add indirection.
class_name HllBossBattle
extends RefCounted
## A boss fight: one HllBattleEngine plus the boss on top of it. The engine stays the
## only authority over damage, statuses, rounds and outcomes. This class decides what the
## boss announces each round, moves it through its phases, opens its weak point when
## the party cooperates, runs its mechanic, adapts to the party's favourite moves and
## talks. It uses only the engine's public state.
##
## Drive the fight with `tick`, never with `engine.tick`, so the boss can plan the next
## round. Party actions go straight to `engine.submit`. `snapshot` gives a screen
## everything it needs, `plan` is the telegraphed intent of the current round.
##
## Everything is deterministic from the seed, the boss, the memory and the accepted
## inputs: the boss has its own seeded generator and reads no clock.

const ERR_BAD_SETUP := &"bad_setup"
const ERR_BAD_BOSS := &"bad_boss"
const ERR_LOCKED := &"locked"
const RNG_SALT := 0x5BD1E995
const MAX_LOG := 4000
const HURT_BELOW := 0.5
## Bark trigger -> boss-move sound played with it (live game only).
const BARK_STINGS := {
	&"exposed": &"boss_weak_open",
	&"phase": &"boss_phase",
	&"defeat": &"boss_defeat",
}
const GENERATED_TAG: StringName = &"generated"
const GENERATED_KEY := "generated"
const BARK_NOVELTY: StringName = &"boss_bark"

var error: StringName = &""
var engine: HllBattleEngine = null
var def: HllBossDef = null
var enemy: HllEnemy = null
var rng: HllBattleRng = null
var plan: HllBossPlan = null
var phase_index: int = 0
var adapt_level: int = 0
var favourite: StringName = &""
var exposed_this_round: bool = false
var exposures: int = 0
## What the party did this fight: baby move id (as text) -> times used.
var fight_move_use: Dictionary = {}
## The boss's own event log: round, type, ref, amount and text.
var log: Array[Dictionary] = []

var _setup: Setup = null
var _mechanic: HllBossMechanic = null
var _moves: Dictionary = {}
var _statuses: Dictionary = {}
var _cursor: int = 0
var _last_choice: StringName = &""
var _last_sequence: StringName = &""
var _hurt_said: bool = false
var _adapt_said: bool = false
var _finished: bool = false
var _phases_seen: Array[StringName] = []
var _sequences_used: Array[StringName] = []
var _quirk_effect: StringName = &""
var _quirk_strength: int = 0
var _quirk_bark: String = ""


## Everything a fight needs. `novelty` and `unlocks` are the campaign's shared history and
## unlock list (D231): the variety's HllNovelty and the world's HllUnlocks.
class Setup:
	extends RefCounted
	var seed_value: int = 0
	var party: Array[HllBattleParticipant] = []
	var def: HllBossDef = null
	var registry: HllRegistry = null
	var memory: HllBossMemory = null
	var novelty: HllNovelty = null
	var unlocks: HllUnlocks = null
	var sequences: HllBossSequences = null
	var variant: HllBossVariant = null
	var start_msec: int = 0
	## The length of a planning window. 0 keeps the engine's own.
	var round_msec: int = 0
	## The campaign's equipment, for the functions it adds to the engine. Optional.
	var progress: HllCampaignProgress = null
	## Extra moves, statuses and combos the party may bring (the household's lent skills, D201).
	var arsenal: HllEffectsBattle = null

	static func create(
		seed_in: int,
		party_in: Array[HllBattleParticipant],
		def_in: HllBossDef,
		memory_in: HllBossMemory,
		novelty_in: HllNovelty,
		unlocks_in: HllUnlocks,
		registry_in: HllRegistry = null
	) -> Setup:
		var setup := Setup.new()
		setup.seed_value = seed_in
		setup.party = party_in
		setup.def = def_in
		setup.memory = memory_in
		setup.registry = registry_in if registry_in != null else HllContent.shared()
		setup.novelty = novelty_in
		setup.unlocks = unlocks_in
		setup.sequences = HllBossSequences.live(memory_in, setup.novelty)
		return setup

	## A setup with `size` babies who know every baby move, a fresh memory, a fresh history and
	## an unlock list that opens this boss: the content check's own fight, not a campaign's.
	static func trial(def_in: HllBossDef, size: int, registry_in: HllRegistry) -> Setup:
		var moves := HllBattleData.baby_move_ids(registry_in)
		var seats: Array[HllBattleParticipant] = []
		for i in size:
			seats.append(
				HllBattleParticipant.make(
					StringName("trial_%d" % i), "Trial %d" % i, HllBattleData.CHECK_SEAT_HP, moves
				)
			)
		var setup := Setup.create(
			0, seats, def_in, HllBossMemory.new(), HllNovelty.new(), HllUnlocks.new(), registry_in
		)
		setup.unlocks.grant(def_in.unlock_id, "trial")
		return setup


## Starts a fight. Check `error`: empty means the fight runs.
static func start(setup: Setup) -> HllBossBattle:
	var battle := HllBossBattle.new()
	battle.error = battle._begin(setup)
	return battle


## Advances the host clock. Returns true when a round resolved.
func tick(now_msec: int) -> bool:
	if engine == null or _finished or not engine.tick(now_msec):
		return false
	_after_round()
	return true


func is_finished() -> bool:
	return _finished


# --- the context mechanics and quirks work through ------------------------------


func boss_id() -> StringName:
	return enemy.id


func boss() -> HllBattleFighter:
	return engine.fighter(enemy.id)


func size() -> int:
	return engine.party_size


func current_phase() -> HllBossPhase:
	return def.phases[phase_index]


func living_party() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in engine.party_ids():
		if engine.fighter(id).alive():
			out.append(id)
	return out


## Every move any baby in the party knows, sorted.
func party_move_ids() -> Array[StringName]:
	var seen: Dictionary = {}
	for id in engine.party_ids():
		for move_id in engine.fighter(id).move_ids:
			seen[String(move_id)] = true
	var names: Array = seen.keys()
	names.sort()
	var out: Array[StringName] = []
	for name: String in names:
		out.append(StringName(name))
	return out


func name_of(id: StringName) -> String:
	var member := engine.fighter(id)
	return member.display_name if member != null else String(id)


func move_name(move_id: StringName) -> String:
	var move := engine.move_data(move_id)
	return move.display_name if move != null else String(move_id)


func is_exposed() -> bool:
	return boss().statuses.has(HllBossDef.EXPOSED_STATUS)


## A tuning value: this phase's param, else the boss's, else `fallback`.
func param(key: StringName, fallback: float) -> float:
	var name := String(key)
	if current_phase().params.has(name):
		return float(current_phase().params[name])
	return float(def.params.get(name, fallback))


## An authored line of the boss in the current language.
func line(key: StringName) -> String:
	var name := "line_%s" % key
	return HllBossData.text(def.id, name, String(def.lines.get(String(key), "")))


func has_status(target_id: StringName, status_id: StringName) -> bool:
	var member := engine.fighter(target_id)
	return member != null and member.statuses.has(status_id)


## Puts a known status on a standing fighter for its normal duration. A running copy
## keeps the longer time. Returns false when nothing was applied.
func add_status(target_id: StringName, status_id: StringName) -> bool:
	var member := engine.fighter(target_id)
	var status := _statuses.get(status_id) as HllStatus
	if member == null or status == null or not member.alive():
		return false
	var running := int(member.statuses.get(status_id, 0))
	member.statuses[status_id] = clampi(
		maxi(running, status.turns), 1, maxi(status.turns, status.max_turns)
	)
	return true


func clear_status(target_id: StringName, status_id: StringName) -> void:
	var member := engine.fighter(target_id)
	if member != null:
		member.statuses.erase(status_id)


## Heals the boss and returns what it actually gained.
func heal_boss(amount: int) -> int:
	var body := boss()
	if amount <= 0 or not body.alive():
		return 0
	var gained := mini(amount, body.max_hp - body.hp)
	body.hp += gained
	return gained


func set_guard(mult: float) -> void:
	enemy.guard_mult = clampf(mult, 0.05, 1.0)


## Sets what the boss fears. A boss that has studied the party will not fear the
## move the party leans on: it fears the one the party uses least instead.
func set_weakness(move_id: StringName) -> void:
	var chosen := move_id
	if adapt_level >= 1 and favourite != &"" and move_id == favourite:
		var other := _least_used_attack(favourite)
		if other != &"":
			chosen = other
			if not _adapt_said:
				_adapt_said = true
				say(&"adapt")
	boss().weakness = chosen


func record(type: StringName, ref: StringName, amount: int, text: String = "") -> void:
	if log.size() >= MAX_LOG:
		return
	log.append(
		{"round": engine.round_number, "type": type, "ref": ref, "amount": amount, "text": text}
	)


## The boss says a line for `trigger`, preferring one it has not said before.
func say(trigger: StringName) -> String:
	var lines: Array = def.barks.get(String(trigger), [])
	if lines.is_empty():
		return ""
	var best := 0
	var best_score := -1.0
	for n in lines.size():
		var fresh := _setup.novelty.score(BARK_NOVELTY, _bark_key(trigger, n))
		if fresh > best_score:
			best_score = fresh
			best = n
	var key := _bark_key(trigger, best)
	_setup.novelty.mark(BARK_NOVELTY, key)
	_setup.memory.record_bark(String(key))
	var text := HllBossData.text(def.id, "bark_%s_%d" % [trigger, best], String(lines[best]))
	record(&"bark", trigger, best, text)
	var voice := HllVoice.get_voice()
	if voice != null and voice.active:
		voice.speak_text(text, StringName("boss_%s" % def.id), "", &"", true)
	_sting(BARK_STINGS.get(trigger, &""))
	return text


## The plan for `choice` with its own move.
func plan_for(choice: HllBossMove, target_override: StringName = &"") -> HllBossPlan:
	if choice.kind == HllBossMove.Kind.SURGE:
		return _surge_plan(choice)
	return plan_for_move(choice, choice.move, target_override)


## The plan for `choice` using `move` instead of the move it carries.
func plan_for_move(
	choice: HllBossMove, move: HllMove, target_override: StringName = &""
) -> HllBossPlan:
	var result := _blank_plan(choice)
	result.move_id = move.id
	var text := _telegraph(choice)
	if move.target == HllMove.Target.ENEMY:
		var wanted := target_override
		if wanted == &"" or not engine.fighter(wanted).alive():
			wanted = _pick_target()
		result.target_id = wanted
		result.label = HllBossData.fill(text, name_of(wanted))
	else:
		result.target_id = boss_id()
		result.label = HllBossData.fill(text, enemy.display_name)
	return result


# --- reading the fight ----------------------------------------------------------


## Digest of the engine log and the boss log, to compare two runs.
func digest() -> int:
	return JSON.stringify([engine.event_log, log]).hash()


## The moves of this fight, keyed by id: the shipped ones, the boss's own and the lent skills.
func move_table() -> Dictionary:
	return _moves


## The statuses of this fight, keyed by id: the shipped ones and the boss's own.
func status_table() -> Dictionary:
	return _statuses


func snapshot() -> Dictionary:
	var out := engine.snapshot()
	out["boss"] = {
		"id": def.id,
		"name": enemy.display_name,
		"phase": phase_index,
		"phase_name": current_phase().display_name,
		"phases": def.phases.size(),
		"plan": plan.to_dict() if plan != null else {},
		"exposed": is_exposed(),
		"weakness": boss().weakness,
		"weak_combos": current_phase().weak_combos.duplicate(),
		"cooperative": living_party().size() >= 2,
		"mechanic": _mechanic.state(),
		"adapt_level": adapt_level,
		"favourite": favourite,
	}
	return out


## The boss's result once the fight is over, else an empty dictionary.
func report() -> Dictionary:
	if not _finished:
		return {}
	return {
		"boss": def.id,
		"outcome": engine.outcome,
		"rounds": engine.round_number,
		"phases_seen": _phases_seen.duplicate(),
		"exposures": exposures,
		"adapt_level": adapt_level,
		"favourite": favourite,
		"sequences": _sequences_used.duplicate(),
		"digest": digest(),
	}


# --- starting -------------------------------------------------------------------


func _begin(setup: Setup) -> StringName:
	if (
		setup == null
		or setup.def == null
		or setup.registry == null
		or setup.memory == null
		or setup.novelty == null
		or setup.unlocks == null
		or setup.sequences == null
	):
		return ERR_BAD_SETUP
	_setup = setup
	def = setup.def
	if not HllBossData.def_problems(def, setup.registry, false).is_empty():
		return ERR_BAD_BOSS
	if not setup.unlocks.is_unlocked(def.unlock_id):
		return ERR_LOCKED
	_mechanic = HllBossMechanics.create(def.mechanic)
	rng = HllBattleRng.from_seed(setup.seed_value * 31 + RNG_SALT)
	adapt_level = HllBossScaling.adapt_level(setup.memory)
	var liked := setup.memory.favourite_moves(1)
	favourite = liked[0] if not liked.is_empty() else &""
	_read_variant()
	_moves = HllBossData.move_table(setup.registry, def)
	_statuses = HllBossData.status_table(setup.registry, def)
	if setup.variant != null and setup.variant.extra_move != null:
		_add_variant_content(setup.variant)
	_build_enemy()
	engine = HllBattleEngine.new()
	engine.progress = setup.progress
	if setup.round_msec > 0:
		engine.round_msec = setup.round_msec
	var combos := HllBossData.combo_list(setup.registry)
	if setup.arsenal != null:
		_moves.merge(setup.arsenal.moves())
		_statuses.merge(setup.arsenal.statuses())
		combos = setup.arsenal.combos()
	var failure := engine.setup(
		setup.seed_value, setup.party, enemy, _moves, _statuses, combos, setup.start_msec
	)
	if failure != &"":
		engine = null
		return failure
	_cursor = engine.event_log.size()
	_mechanic.on_start(self)
	_open_fight()
	_enter_phase(0)
	_plan_next()
	return &""


func _read_variant() -> void:
	var variant := _setup.variant
	if variant != null:
		_quirk_effect = variant.quirk_effect
		_quirk_strength = variant.quirk_strength
		_quirk_bark = variant.quirk_bark
	elif def.params.has("quirk_effect"):
		_quirk_effect = StringName(String(def.params["quirk_effect"]))
		_quirk_strength = int(def.params.get("quirk_strength", 0))
		_quirk_bark = String(def.params.get("quirk_bark", ""))


func _add_variant_content(variant: HllBossVariant) -> void:
	_moves[variant.extra_move.move.id] = variant.extra_move.move
	if variant.extra_status != null:
		_statuses[variant.extra_status.id] = variant.extra_status


func _build_enemy() -> void:
	var variant := _setup.variant
	var hp_mult := variant.hp_mult if variant != null else 1.0
	enemy = HllEnemy.new()
	enemy.id = def.id
	enemy.display_name = variant.display_name if variant != null else _name()
	enemy.hp = clampi(
		HllBossScaling.adapt_hp(
			roundi(float(def.base_hp) * hp_mult * HllBossScaling.hp_share(_setup.party.size())),
			adapt_level
		),
		1,
		HllBattleEngine.MAX_HP
	)
	enemy.look = def.look
	enemy.parts = PackedStringArray(def.params.get("parts", []))
	enemy.flavor = HllBossData.text(def.id, "flavor", def.flavor)
	enemy.surge_every = 0
	enemy.moves = _attack_moves(def.phases[0])
	enemy.weakness = _base_weakness(def.phases[0])


func _name() -> String:
	return HllBossData.text(def.id, "name", def.display_name)


func _open_fight() -> void:
	say(&"open")
	if _quirk_bark != "":
		record(&"quirk", _quirk_effect, 0, _quirk_bark)
	if adapt_level > 0 and favourite != &"":
		record(&"adapt", favourite, adapt_level)


# --- each round -----------------------------------------------------------------


func _after_round() -> void:
	var events := _new_events()
	_count_party_moves(events)
	if engine.phase == HllBattleEngine.Phase.FINISHED:
		_finish()
		return
	exposed_this_round = false
	for event in events:
		if event["type"] == &"downed" and engine.fighter(event["target"]).side == &"party":
			say(&"downed")
			break
	_check_exposure(events)
	_check_phase()
	_mechanic.on_round_end(self, events)
	_run_quirk()
	_check_hurt()
	_plan_next()


func _new_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(_cursor, engine.event_log.size()):
		out.append(engine.event_log[i])
	_cursor = engine.event_log.size()
	return out


func _count_party_moves(events: Array[Dictionary]) -> void:
	for event in events:
		if event["type"] != &"move_used":
			continue
		var actor := engine.fighter(event["actor"])
		if actor == null or actor.side != &"party":
			continue
		var key := String(event["ref"])
		fight_move_use[key] = int(fight_move_use.get(key, 0)) + 1
		_setup.memory.record_move_use(StringName(key))


func _check_exposure(events: Array[Dictionary]) -> void:
	var phase := current_phase()
	var opened := false
	if living_party().size() >= 2:
		for event in HllBossMechanic.events_of(events, &"combo"):
			if phase.weak_combos.has(StringName(event["ref"])):
				opened = true
	else:
		opened = not HllBossMechanic.events_of(events, &"weakness").is_empty()
	if not opened or not boss().alive():
		return
	exposed_this_round = true
	exposures += 1
	add_status(boss_id(), HllBossDef.EXPOSED_STATUS)
	record(&"exposed", phase.id, exposures)
	say(&"exposed")
	_mechanic.on_exposed(self)


func _check_phase() -> void:
	var share := float(boss().hp) / float(boss().max_hp)
	var next := phase_index
	while next + 1 < def.phases.size() and share < def.phases[next + 1].enter_below:
		next += 1
	if next != phase_index:
		_enter_phase(next)


func _enter_phase(index: int) -> void:
	phase_index = index
	var phase := def.phases[index]
	enemy.guard_mult = clampf(phase.guard_mult, 0.05, 1.0)
	enemy.guard_break_rounds = maxi(1, phase.guard_break_rounds)
	enemy.moves = _attack_moves(phase)
	if not _phases_seen.has(phase.id):
		_phases_seen.append(phase.id)
	set_weakness(_base_weakness(phase))
	_mechanic.on_phase(self)
	var text := HllBossData.text(def.id, "phase_%d_line" % index, phase.enter_line)
	record(&"phase", phase.id, index, text)
	if index > 0:
		say(&"phase")


func _run_quirk() -> void:
	if _quirk_effect != &"" and boss().alive():
		HllQuirks.apply(self, _quirk_effect, _quirk_strength, _quirk_bark)


func _check_hurt() -> void:
	var share := float(boss().hp) / float(boss().max_hp)
	if not _hurt_said and share < HURT_BELOW:
		_hurt_said = true
		say(&"hurt")


func _finish() -> void:
	_finished = true
	var won: bool = engine.outcome == &"won"
	say(&"defeat" if won else &"victory")
	var key := GENERATED_KEY if def.tags.has(GENERATED_TAG) else String(def.id)
	_setup.memory.record_fight(StringName(key), won, engine.round_number)
	if won and not def.tags.has(GENERATED_TAG):
		_setup.unlocks.grant(StringName("beat_%s" % def.id), "boss_defeated")


# --- planning -------------------------------------------------------------------


func _plan_next() -> void:
	var phase := current_phase()
	var candidates := _candidates(phase)
	var choice := _mechanic.force(self, candidates)
	if choice == null:
		var allowed := _mechanic.filter(self, candidates)
		choice = _pick(allowed if not allowed.is_empty() else candidates)
	plan = _mechanic.resolve(self, choice)
	plan.round_number = engine.round_number
	plan.sequence_id = _setup.sequences.pick(phase.sequence_ids, _last_sequence)
	_last_sequence = plan.sequence_id
	_sequences_used.append(plan.sequence_id)
	_last_choice = choice.id
	_announce(plan)
	record(&"intent", plan.move_id if not plan.surge else choice.id, 0, plan.label)
	_sting(&"boss_surge" if plan.surge else &"boss_telegraph")


## A boss-move sound for the live game (never in headless simulations).
func _sting(id: StringName) -> void:
	if id == &"":
		return
	var voice := HllVoice.get_voice()
	if voice == null or not voice.active:
		return
	var audio := voice.get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		audio.play_sfx(id, 0.02)


func _candidates(phase: HllBossPhase) -> Array[HllBossMove]:
	var out: Array[HllBossMove] = []
	for boss_move in phase.moves:
		if boss_move.min_party <= engine.party_size:
			out.append(boss_move)
	var variant := _setup.variant
	if variant != null and variant.extra_move != null:
		out.append(variant.extra_move)
	return out


func _pick(pool: Array[HllBossMove]) -> HllBossMove:
	var choices: Array[HllBossMove] = []
	for boss_move in pool:
		if boss_move.id != _last_choice:
			choices.append(boss_move)
	if choices.is_empty():
		choices = pool
	var total := 0
	for boss_move in choices:
		total += _weight(boss_move)
	var roll := rng.range_int(0, total - 1)
	for boss_move in choices:
		roll -= _weight(boss_move)
		if roll < 0:
			return boss_move
	return choices[choices.size() - 1]


func _weight(boss_move: HllBossMove) -> int:
	var weight := boss_move.weight
	if favourite != &"" and boss_move.counters.has(favourite):
		weight += boss_move.weight * HllBossScaling.ADAPT_WEIGHT_PER_LEVEL * adapt_level
	return weight


func _announce(chosen: HllBossPlan) -> void:
	var intent := engine.intent
	intent.staggered = false
	intent.label = chosen.label
	if chosen.surge:
		intent.kind = HllBattleIntent.Kind.SURGE
		intent.move_id = &""
		intent.target_id = &""
		enemy.surge_power = chosen.surge_power
		enemy.surge_name = chosen.surge_name
	else:
		intent.kind = HllBattleIntent.Kind.ATTACK
		intent.move_id = chosen.move_id
		intent.target_id = chosen.target_id


func _blank_plan(choice: HllBossMove) -> HllBossPlan:
	var result := HllBossPlan.new()
	result.round_number = engine.round_number
	result.choice = choice
	result.tag = choice.tag
	return result


func _surge_plan(choice: HllBossMove) -> HllBossPlan:
	var result := _blank_plan(choice)
	result.surge = true
	result.surge_power = HllBossScaling.surge_power(choice.surge_power, engine.party_size)
	result.surge_name = _surge_name(choice)
	result.label = _telegraph(choice)
	return result


func _pick_target() -> StringName:
	var living := living_party()
	return living[rng.range_int(0, living.size() - 1)] if not living.is_empty() else &""


func _telegraph(choice: HllBossMove) -> String:
	var where := _locate(choice)
	if where.x < 0:
		return choice.telegraph
	return HllBossData.text(
		def.id, "phase_%d_move_%d_telegraph" % [where.x, where.y], choice.telegraph
	)


func _surge_name(choice: HllBossMove) -> String:
	var where := _locate(choice)
	if where.x < 0:
		return choice.surge_name
	return HllBossData.text(
		def.id, "phase_%d_move_%d_surge_name" % [where.x, where.y], choice.surge_name
	)


## (phase index, move index) of an authored move, or (-1, -1) for an extra move.
func _locate(choice: HllBossMove) -> Vector2i:
	for i in def.phases.size():
		var j := def.phases[i].moves.find(choice)
		if j >= 0:
			return Vector2i(i, j)
	return Vector2i(-1, -1)


func _attack_moves(phase: HllBossPhase) -> Array[HllMove]:
	var out: Array[HllMove] = []
	for boss_move in phase.moves:
		if boss_move.kind == HllBossMove.Kind.ATTACK and boss_move.min_party <= _setup.party.size():
			out.append(boss_move.move)
	var variant := _setup.variant
	if variant != null and variant.extra_move != null and variant.extra_move.move != null:
		out.append(variant.extra_move.move)
	return out


func _base_weakness(phase: HllBossPhase) -> StringName:
	var variant := _setup.variant
	if variant != null and variant.weakness_move != &"":
		return variant.weakness_move
	return phase.weakness


## The attack move the party has used least over the campaign, other than `skip`.
func _least_used_attack(skip: StringName) -> StringName:
	var best: StringName = &""
	var best_uses := 1 << 30
	for move_id in party_move_ids():
		var move := engine.move_data(move_id)
		if move_id == skip or move == null or move.kind != HllMove.Kind.ATTACK:
			continue
		var uses := int(_setup.memory.move_use.get(String(move_id), 0))
		if uses < best_uses:
			best_uses = uses
			best = move_id
	return best


func _bark_key(trigger: StringName, n: int) -> StringName:
	return StringName("%s:%s:%d" % [def.id, trigger, n])
