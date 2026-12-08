class_name HllBattleSim
extends RefCounted
## Headless harness: plays whole battles from a seed with simulated clients
## (active, flaky and idle players, plus hostile requests) and checks the
## engine invariants after every round. The simulation uses its own seeded
## generator, so a seed names one exact battle.

enum Persona { ACTIVE, FLAKY, IDLE }

const HOSTILE_CHANCE := 0.25
const MAX_STEPS := HllBattleEngine.MAX_ROUNDS + 5


## Builds the engine for `seed_value` (party size, enemy and moves all derive
## from it) and plays it to the end. Use `engine_for` to rebuild the same
## battle for inspection.
static func run(seed_value: int) -> HllBattleSimReport:
	var report := HllBattleSimReport.new()
	report.seed_value = seed_value
	var rng := HllBattleRng.from_seed(seed_value * 7919 + 13)
	var engine := engine_for(seed_value)
	if engine == null:
		report.problems.append("setup failed")
		return report
	report.party_size = engine.party_size
	report.enemy_id = engine.enemy_id
	var personas := _personas(engine, rng)
	var steps := 0
	while engine.phase == HllBattleEngine.Phase.PLANNING and steps < MAX_STEPS:
		steps += 1
		var before_round := engine.round_number
		var latest := _play_round(engine, personas, rng, report)
		if not engine.tick(latest):
			engine.tick(engine.round_deadline_msec)
		if engine.phase == HllBattleEngine.Phase.PLANNING and engine.round_number <= before_round:
			report.problems.append("round %d did not advance" % before_round)
			break
		for problem in engine.check_invariants():
			report.problems.append("round %d: %s" % [before_round, problem])
	if engine.phase != HllBattleEngine.Phase.FINISHED:
		report.problems.append("battle did not finish")
	report.problems.append_array(check_log(engine.event_log))
	report.outcome = engine.outcome
	report.rounds = engine.round_number
	report.digest = engine.log_digest()
	report.event_count = engine.event_log.size()
	return report


## The battle a seed names: 1..6 babies, one enemy, four moves each.
static func engine_for(seed_value: int) -> HllBattleEngine:
	var rng := HllBattleRng.from_seed(seed_value * 31 + 5)
	var size := rng.range_int(HllBattleEngine.MIN_PARTY, HllBattleEngine.MAX_PARTY)
	var enemies := HllBattleData.enemy_ids()
	var enemy_id := enemies[rng.range_int(0, enemies.size() - 1)]
	var party: Array[HllBattleParticipant] = []
	for i in size:
		var pool: Array[StringName] = HllBattleData.baby_move_ids()
		var picks: Array[StringName] = []
		while picks.size() < 4:
			picks.append(pool.pop_at(rng.range_int(0, pool.size() - 1)))
		party.append(
			HllBattleParticipant.make(
				StringName("baby_%d" % i), "Baby %d" % i, rng.range_int(40, 80), picks
			)
		)
	return HllBattleEngine.create_default(seed_value, party, enemy_id, 0)


## Scans an event log for broken ordering: sequence numbers, one party move
## per actor per round, and exactly one battle_end at the very end.
static func check_log(event_log: Array[Dictionary]) -> Array[String]:
	var problems: Array[String] = []
	var moves_seen: Dictionary = {}
	var ends := 0
	var last_seq := 0
	for event in event_log:
		if int(event["seq"]) != last_seq + 1:
			problems.append("seq jumped at %d" % int(event["seq"]))
		last_seq = int(event["seq"])
		if event["type"] == &"battle_end":
			ends += 1
		elif ends > 0:
			problems.append("event after battle_end: %s" % event["type"])
		if event["type"] == &"move_used" and String(event["actor"]).begins_with("baby_"):
			var key := "%d/%s" % [int(event["round"]), event["actor"]]
			if moves_seen.has(key):
				problems.append("double action %s" % key)
			moves_seen[key] = true
	if ends != 1:
		problems.append("battle_end count %d" % ends)
	return problems


static func _personas(engine: HllBattleEngine, rng: HllBattleRng) -> Dictionary:
	var out := {}
	for id in engine.party_ids():
		var roll := rng.next_float()
		out[id] = (
			Persona.ACTIVE if roll < 0.6 else (Persona.FLAKY if roll < 0.85 else Persona.IDLE)
		)
	return out


## Submits this round's actions and returns the latest request time used.
static func _play_round(
	engine: HllBattleEngine, personas: Dictionary, rng: HllBattleRng, report: HllBattleSimReport
) -> int:
	var latest := engine.round_started_msec
	for id in engine.party_ids():
		var persona: Persona = personas[id]
		if persona == Persona.IDLE or (persona == Persona.FLAKY and rng.chance(0.5)):
			continue
		var member := engine.fighter(id)
		var moves := engine.legal_moves(id)
		if moves.is_empty():
			continue
		var move_id := moves[rng.range_int(0, moves.size() - 1)]
		var targets := engine.legal_targets(id, move_id)
		var accuracy := rng.next_float() if rng.chance(0.8) else 0.0
		var crit := accuracy >= HllBattleEngine.CRIT_MIN_ACCURACY and rng.chance(0.5)
		var move := engine.move_data(move_id)
		var at := engine.round_started_msec + int(move.length_beats * HllBattleEngine.BEAT_MSEC)
		at += rng.range_int(0, 1500)
		latest = maxi(latest, at)
		if rng.chance(HOSTILE_CHANCE):
			_hostile(engine, id, move_id, at, rng, report)
		var receipt := engine.submit(
			id,
			engine.round_number,
			move_id,
			targets[rng.range_int(0, targets.size() - 1)],
			accuracy,
			rng.next_float(),
			crit,
			at
		)
		_count(report, receipt)
		if member.downed and receipt.accepted:
			report.problems.append("downed %s was accepted" % id)
		if rng.chance(HOSTILE_CHANCE):
			_count(
				report,
				engine.submit(
					id, engine.round_number, move_id, targets[0], accuracy, 0.5, false, at
				)
			)
	return latest


## Sends one hostile request and checks it is rejected without touching state.
static func _hostile(
	engine: HllBattleEngine,
	actor_id: StringName,
	move_id: StringName,
	at: int,
	rng: HllBattleRng,
	report: HllBattleSimReport
) -> void:
	var before := JSON.stringify(engine.snapshot())
	var log_size := engine.event_log.size()
	var receipt: HllBattleReceipt
	match rng.range_int(0, 4):
		0:
			receipt = engine.submit(
				actor_id, engine.round_number, &"no_such_move", actor_id, 0.5, 0.5, false, at
			)
		1:
			receipt = engine.submit(
				actor_id, engine.round_number, move_id, &"nobody", 0.5, 0.5, false, at
			)
		2:
			receipt = engine.submit(
				actor_id, engine.round_number, move_id, actor_id, NAN, 0.5, false, at
			)
		3:
			receipt = engine.submit(
				actor_id, engine.round_number - 1, move_id, actor_id, 0.5, 0.5, false, at
			)
		_:
			receipt = engine.submit(
				actor_id,
				engine.round_number,
				move_id,
				actor_id,
				0.5,
				0.5,
				false,
				engine.round_deadline_msec + 1
			)
	_count(report, receipt)
	if receipt.accepted:
		report.problems.append("hostile request accepted for %s" % actor_id)
	if JSON.stringify(engine.snapshot()) != before or engine.event_log.size() != log_size:
		report.problems.append("rejected request changed state for %s" % actor_id)


static func _count(report: HllBattleSimReport, receipt: HllBattleReceipt) -> void:
	if receipt.accepted:
		report.accepted += 1
	else:
		report.rejected += 1
