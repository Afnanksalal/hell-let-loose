class_name HllBossSim
extends RefCounted
## Plays whole boss fights headless with three kinds of party and checks the engine and
## boss invariants after every round. A seed, a boss, a party size and a persona name
## one exact fight.

enum Persona { SMART, MASH, SLEEPY }

const SEAT_HP := 70
const MAX_STEPS := HllBattleEngine.MAX_ROUNDS + 5
const PAIRS: Array = [
	[&"tantrum_wail", &"diaper_bomb"],
	[&"spit_up_splash", &"teething_chomp"],
]


class Report:
	extends RefCounted
	var boss_id: StringName = &""
	var party_size: int = 0
	var persona: Persona = Persona.SMART
	var outcome: StringName = &""
	var rounds: int = 0
	var exposures: int = 0
	var phases_seen: int = 0
	var digest: int = 0
	var sequences: Array[StringName] = []
	var intents: Dictionary = {}
	var problems: Array[String] = []


static func party(size: int) -> Array[HllBattleParticipant]:
	return HllBattleFixture.party(size, SEAT_HP)


static func setup_for(
	seed_value: int,
	def: HllBossDef,
	size: int,
	memory: HllBossMemory,
	variant: HllBossVariant = null
) -> HllBossBattle.Setup:
	var setup := HllBossBattle.Setup.create(
		seed_value,
		party(size),
		def,
		memory,
		HllBossShared.novelty(memory),
		HllBossShared.unlocks(memory)
	)
	setup.unlocks.grant(def.unlock_id, &"test")
	setup.variant = variant
	return setup


static func run(
	seed_value: int,
	def: HllBossDef,
	size: int,
	persona: Persona,
	memory: HllBossMemory = null,
	variant: HllBossVariant = null
) -> Report:
	var report := Report.new()
	report.boss_id = def.id
	report.party_size = size
	report.persona = persona
	var mem := memory if memory != null else HllBossMemory.new()
	var battle := HllBossBattle.start(setup_for(seed_value, def, size, mem, variant))
	if battle.error != &"":
		report.problems.append("start failed: %s" % battle.error)
		return report
	var last_phase := 0
	var steps := 0
	while not battle.is_finished() and steps < MAX_STEPS:
		steps += 1
		var before := battle.engine.round_number
		_note_plan(battle, report)
		step(battle, persona)
		if battle.is_finished():
			break
		if battle.engine.round_number <= before:
			report.problems.append("round %d did not advance" % before)
			break
		for problem in battle.engine.check_invariants():
			report.problems.append("round %d: %s" % [before, problem])
		for problem in check_boss(battle, last_phase):
			report.problems.append("round %d: %s" % [before, problem])
		last_phase = battle.phase_index
	if not battle.is_finished():
		report.problems.append("fight did not finish")
	var summary := battle.report()
	report.outcome = battle.engine.outcome
	report.rounds = battle.engine.round_number
	report.exposures = battle.exposures
	report.phases_seen = (summary.get("phases_seen", []) as Array).size()
	report.digest = battle.digest()
	return report


## Plays one round: every living baby acts as `persona` would, then the round resolves.
static func step(battle: HllBossBattle, persona: Persona) -> void:
	var latest := _play_round(battle, persona)
	if not battle.tick(latest):
		battle.tick(battle.engine.round_deadline_msec)


## Broken boss invariants right now. Empty means consistent.
static func check_boss(battle: HllBossBattle, previous_phase: int) -> Array[String]:
	var out: Array[String] = []
	var engine := battle.engine
	if battle.phase_index < previous_phase:
		out.append("phase went backwards")
	if engine.intent == null or engine.intent.label.is_empty():
		out.append("no telegraphed intent")
	elif engine.intent.kind == HllBattleIntent.Kind.ATTACK:
		if engine.move_data(engine.intent.move_id) == null:
			out.append("intent move %s is unknown" % engine.intent.move_id)
		if not engine.fighter(engine.intent.target_id).alive():
			out.append("intent aims at a fighter that is down")
	if battle.enemy.guard_mult <= 0.0 or battle.enemy.guard_mult > 1.0:
		out.append("guard %f is out of range" % battle.enemy.guard_mult)
	var weak := engine.move_data(battle.boss().weakness)
	if weak == null or weak.kind != HllMove.Kind.ATTACK:
		out.append("weakness %s is not an attack" % battle.boss().weakness)
	if battle.plan == null or battle.plan.sequence_id == &"":
		out.append("no fight sequence chosen")
	return out


static func _note_plan(battle: HllBossBattle, report: Report) -> void:
	if battle.plan == null:
		return
	var key := battle.plan.choice.id
	report.intents[key] = int(report.intents.get(key, 0)) + 1
	report.sequences.append(battle.plan.sequence_id)


## Submits one action per living baby and returns the latest request time.
static func _play_round(battle: HllBossBattle, persona: Persona) -> int:
	var engine := battle.engine
	var latest := engine.round_started_msec
	var living: Array[StringName] = []
	for id in engine.party_ids():
		if not engine.fighter(id).downed:
			living.append(id)
	for i in living.size():
		var pick := _choose(battle, persona, living, i)
		var move_id: StringName = pick[0]
		var aim: StringName = pick[1]
		var accuracy: float = pick[2]
		var defense: float = pick[3]
		var when := HllBattleFixture.at(engine, move_id)
		engine.submit(living[i], engine.round_number, move_id, aim, accuracy, defense, false, when)
		latest = maxi(latest, when)
	return latest


## [move, target, accuracy, defense] for baby number `index` among `living`.
static func _choose(
	battle: HllBossBattle, persona: Persona, living: Array[StringName], index: int
) -> Array:
	var engine := battle.engine
	var actor := living[index]
	match persona:
		Persona.MASH:
			return [&"diaper_bomb", battle.boss_id(), 0.7, 0.4]
		Persona.SLEEPY:
			return [&"nap_shield", actor, 0.5, 0.3]
	if living.size() >= 2 and index < 2:
		var pair: Array = PAIRS[engine.round_number % 2]
		return [pair[index], battle.boss_id(), 0.9, 0.8]
	var hurt := _needs_help(battle, actor)
	if hurt != &"":
		return [&"cuddle_heal", hurt, 0.9, 0.8]
	if living.size() == 1:
		var self_share := float(engine.fighter(actor).hp) / float(engine.fighter(actor).max_hp)
		if self_share < 0.5:
			return [&"cuddle_heal", actor, 0.9, 0.8]
		return [battle.boss().weakness, battle.boss_id(), 0.9, 0.8]
	return [&"binky_blast", battle.boss_id(), 0.9, 0.8]


static func _needs_help(battle: HllBossBattle, helper: StringName) -> StringName:
	var worst: StringName = &""
	var worst_share := 0.5
	for id in battle.engine.party_ids():
		var member := battle.engine.fighter(id)
		var share := float(member.hp) / float(member.max_hp)
		if id != helper and share < worst_share:
			worst = id
			worst_share = share
	return worst
