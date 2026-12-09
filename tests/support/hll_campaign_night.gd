class_name HllCampaignNight
extends RefCounted
## One night's battle for the headless campaign driver. It plays the solo battle of HllBattle
## without the scene: the same seats, foe, fight sequences and engine calls, with a player
## made of code. The player reads the pattern of each fight sequence and plays it with the
## driver's skill (HllSequenceAutoplayer), or presses every note of a rhythm chart a little
## early or late. Nothing here decides the outcome: the engine does, from the accuracies.


## What a night left behind, for the driver's report.
class Result:
	extends RefCounted
	var enemy_id: StringName = &""
	var boss: bool = false
	var won: bool = false
	var rounds: int = 0
	var engine: HllBattleEngine = null
	var kinds: Array[StringName] = []
	var revives: int = 0
	var mentor_helps: int = 0
	var error: StringName = &""


const NOTE_JITTER: float = 0.05
const HEAL_BELOW: float = 0.4
const WEAK_SPOT_CHANCE: float = 0.5
const MAX_ROUND_PICKS: int = 12

## The driver that owns this helper. Held weakly: the driver holds this helper, and a strong
## reference both ways is a cycle that reference counting never frees (every resource the
## campaign loaded stayed in use at exit).
var driver: HllCampaignDriver:
	get:
		return _driver_ref.get_ref() as HllCampaignDriver if _driver_ref != null else null
var result: Result = Result.new()

var _driver_ref: WeakRef = null
var _foe: HllFoe
var _seq_seed: int = 0
var _history: HllSequenceHistory
var _turn_counter: int = 0
var _request_counter: int = 0
var _rng: RandomNumberGenerator
var _mentor_tried: bool = false


func _init(p_driver: HllCampaignDriver) -> void:
	_driver_ref = weakref(p_driver)


## Plays the night against `enemy_id` (the foe the front chose; `plan` its boss plan or null).
## The campaign gets the engine's outcome and the household the night's record, as in the
## game. Returns the result.
func play(enemy_id: StringName) -> Result:
	var campaign := driver.campaign
	_rng = driver.rng_for("night")
	result.enemy_id = enemy_id
	var party_ids: Array[StringName] = []
	for member: Dictionary in driver.party:
		party_ids.append(StringName(member["id"]))
	for problem in HllBattleItems.restock(driver.items, party_ids, campaign.day_index):
		push_warning("HllCampaignNight: battle items: %s" % problem)
	driver.items.release_absent(HllBattleItems.SPOT)
	var options := driver.fights.battle_options()
	var arena: HllBattleSections = options["arena"]
	_history = arena.sequences
	var seats: Array[HllBattleParticipant] = []
	for member: Dictionary in driver.party:
		var seat := HllBattleParty.participant(member, campaign, driver.memory)
		seats.append(
			driver.home.host.engine.battle_participant(seat, HllEffectsBattle.shared().moves())
		)
	_seq_seed = _choose_sequence_seed(party_ids)
	var seed_value: int = campaign.rng_seed * 31 + campaign.day_index
	_foe = HllFoe.for_night(
		enemy_id, options["foe_plan"], seed_value, seats, driver.growth.progress, 0, 0
	)
	result.engine = _foe.engine
	result.boss = _foe.is_boss()
	if _foe.enemy == null or _foe.error != &"" or _foe.engine == null:
		result.error = _foe.error if _foe.error != &"" else HllBattleEngine.ERR_BAD_ENEMY
		return result
	_foe.engine.life = driver.growth.life.effects
	var guard := 0
	while (
		_foe.engine.phase == HllBattleEngine.Phase.PLANNING and guard < HllBattleEngine.MAX_ROUNDS
	):
		guard += 1
		_play_round()
	_finish()
	return result


func _choose_sequence_seed(party_ids: Array[StringName]) -> int:
	var campaign := driver.campaign
	var base: int = (campaign.rng_seed * 31 + campaign.day_index) & 0x7FFFFFFF
	var picked := HllSequenceDirector.fresh_battle_seed(base, _history, party_ids)
	return int(picked["seed"]) & 0x7FFFFFFF


func _play_round() -> void:
	var engine := _foe.engine
	var view := HllBattleView.build(engine)
	var picks: Array[Dictionary] = []
	var acted: Array[StringName] = []
	var next := _next_actor(acted)
	while next != &"" and picks.size() < MAX_ROUND_PICKS:
		acted.append(next)
		var pick := _take_actions(next)
		if not pick.is_empty():
			picks.append(pick)
		next = _next_actor(acted)
	var defense := _defend(view)
	_resolve(picks, defense)


func _next_actor(acted: Array[StringName]) -> StringName:
	for id in _foe.engine.expected_ids():
		if not acted.has(id):
			return id
	return &""


## One baby's turn: a bottle or a mentor first when a friend needs it, then a move and its play.
func _take_actions(id: StringName) -> Dictionary:
	var engine := _foe.engine
	_revive_friend(id)
	_ask_mentor(id)
	var legal := engine.legal_moves(id)
	if legal.is_empty():
		return {}
	var chosen := _choose_move(id, legal)
	driver.memory.use(chosen.id, driver.campaign)
	var target := _target_for(id, chosen)
	var plan := HllSequenceDirector.plan_for_seat(
		_seq_seed, engine.round_number, id, int(chosen.kind)
	)
	plan = _foe.shape_plan(plan, engine.round_number)
	var played: Dictionary
	if StringName(plan["kind"]) == HllRhythmSequence.KIND:
		_turn_counter += 1
		played = _play_chart(chosen, driver.campaign.day_index * 1000 + _turn_counter)
	else:
		played = _play_sequence(plan, id)
	result.kinds.append(StringName(plan["kind"]))
	var accuracy := HllBattleRules.bounded_accuracy(played["accuracy"])
	return {
		"actor": id,
		"move": chosen,
		"target": target,
		"accuracy": accuracy,
		"crit": HllBattleRules.bounded_crit(played["crit"], accuracy),
	}


## A warm bottle wakes a downed friend, once per baby and round.
func _revive_friend(id: StringName) -> void:
	var engine := _foe.engine
	if HllBattleItems.bottle_of(driver.items, id) == &"":
		return
	for other in engine.party_ids():
		if other != id and engine.fighter(other).downed:
			_request_counter += 1
			var request := StringName("revive_%d_%d" % [engine.round_number, _request_counter])
			if HllBattleItems.revive(driver.items, engine, id, other, request).is_empty():
				result.revives += 1
				return


## Once a night, when a friend is down and a grown-up is there to call, the baby calls.
func _ask_mentor(id: StringName) -> void:
	var engine := _foe.engine
	var mentors := driver.growth.life.fight_mentors()
	if _mentor_tried or mentors.is_empty():
		return
	for other in engine.party_ids():
		if engine.fighter(other).downed:
			_mentor_tried = true
			var request := {
				"request_id": 1000 + driver.campaign.day_index,
				"kind": HllSocialHost.KIND_ASK_MENTOR,
				"id": String(mentors[0]),
				"use": "assist",
				"arg": "night_%d" % driver.campaign.day_index,
			}
			var answered := driver.growth.life.assist_battle(
				engine,
				HllGrowthDesk.SOLO_PLAYER_ID,
				id,
				request,
				driver.clock_msec(),
				driver.actor_ids(),
				driver.growth.book
			)
			if answered.ok() and bool(answered.data.get("applied", false)):
				result.mentor_helps += 1
			return


## The move a sensible baby plays: a heal for a friend in trouble, else mostly attacks, with a
## taste for the foe's weak spot.
func _choose_move(id: StringName, legal: Array[StringName]) -> HllMove:
	var engine := _foe.engine
	var heals: Array[HllMove] = []
	var attacks: Array[HllMove] = []
	var others: Array[HllMove] = []
	for move_id in legal:
		var move := engine.move_data(move_id)
		if move == null:
			continue
		match move.kind:
			HllMove.Kind.HEAL:
				heals.append(move)
			HllMove.Kind.ATTACK:
				attacks.append(move)
			_:
				others.append(move)
	if not heals.is_empty() and _hurt_share(id) < HEAL_BELOW:
		return heals[_rng.randi_range(0, heals.size() - 1)]
	var pool: Array[HllMove] = []
	pool.append_array(attacks)
	pool.append_array(others)
	if pool.is_empty():
		pool.append_array(heals)
	var weak := _foe.enemy.weakness
	for move in pool:
		if move.id == weak and _rng.randf() < WEAK_SPOT_CHANCE:
			return move
	return _least_practised(pool)


## A player who wants to get better practises everything: the move its memory has faded most.
## The memory is saved, so a campaign that is loaded makes the same choice.
func _least_practised(pool: Array[HllMove]) -> HllMove:
	var best: HllMove = pool[0]
	var weakest := 2.0
	for move in pool:
		var strength := driver.memory.strength_of(move.id)
		if strength < weakest:
			best = move
			weakest = strength
	return best


## The lowest hp share among the party members, the baby's own included.
func _hurt_share(_id: StringName) -> float:
	var engine := _foe.engine
	var worst := 1.0
	for other in engine.party_ids():
		var member := engine.fighter(other)
		if member.downed:
			continue
		worst = minf(worst, float(member.hp) / float(member.max_hp))
	return worst


## Who a move aims at: the foe, or for a heal or a buff the friend that needs it most.
func _target_for(id: StringName, move: HllMove) -> StringName:
	var targets := _foe.engine.legal_targets(id, move.id)
	if targets.is_empty():
		return id
	if move.target == HllMove.Target.ENEMY:
		return targets[0]
	var best := targets[0]
	var best_share := 2.0
	for target in targets:
		var member := _foe.engine.fighter(target)
		var share := -1.0 if member.downed else float(member.hp) / float(member.max_hp)
		if share < best_share:
			best = target
			best_share = share
	return best


## The party's defense chart for the announced action. Returns the bounded accuracy.
func _defend(view: Dictionary) -> float:
	var move := _foe.defense_move(view["intent"])
	if move == null:
		return 0.0
	_turn_counter += 1
	var played := _play_chart(move, driver.campaign.day_index * 1000 + _turn_counter)
	return HllBattleRules.bounded_accuracy(played["accuracy"])


func _resolve(picks: Array[Dictionary], defense: float) -> void:
	var engine := _foe.engine
	var round_number := engine.round_number
	var latest := engine.round_started_msec
	for pick in picks:
		var move: HllMove = pick["move"]
		var accuracy: float = pick["accuracy"]
		var at := engine.round_started_msec
		if accuracy > 0.0:
			at += int(move.length_beats * HllBattleEngine.BEAT_MSEC)
		latest = maxi(latest, at)
		var receipt := engine.submit(
			pick["actor"],
			round_number,
			move.id,
			pick["target"],
			accuracy,
			defense,
			pick["crit"],
			at
		)
		if receipt.accepted:
			driver.on_battle_move(move.id, pick["actor"])
	if not _foe.tick(latest):
		_foe.tick(engine.round_deadline_msec)


# --- what the player plays -----------------------------------------------------------------


## A rhythm chart pressed note by note, a little early or late, a note missed now and then.
func _play_chart(move: HllMove, turn_id: int) -> Dictionary:
	var run := HllChartRun.new(
		HllBattleData.chart_for(move, turn_id),
		HllBattleClock.seconds_per_beat(),
		HllBattle.LEAD_IN_BEATS
	)
	for i in run.times.size():
		if _rng.randf() > driver.skill:
			continue
		var at := run.times[i] + _rng.randf_range(-NOTE_JITTER, NOTE_JITTER)
		run.press(run.lanes[i], at)
	run.update(run.last_note_time() + HllRhythmJudge.OK_SEC + 1.0)
	return run.result()


## A fight sequence: the reference player's log with some events left out by the skill.
func _play_sequence(plan: Dictionary, id: StringName) -> Dictionary:
	var sequence := HllSequenceDirector.build(plan, HllSequenceDirector.party_for(id))
	if sequence == null:
		return {"accuracy": 0.0, "crit": false}
	var log := HllSequenceAutoplayer.perfect_log(sequence)
	var kept: Array[Dictionary] = []
	for event in log:
		if _rng.randf() <= driver.skill:
			kept.append(event)
	HllSequenceAutoplayer.play(sequence, kept)
	var finished := sequence.finish()
	var score := float(finished["score"])
	var key := HllSequenceDirector.key_of(plan, 1)
	if key >= 0:
		HllSequenceDirector.record(_history, StringName(plan["kind"]), key)
	return {"accuracy": score, "crit": HllSequenceReplay.is_crit(score)}


# --- the end ----------------------------------------------------------------------------------


## Solo: writes the engine's outcome on the campaign and tells the household (HllBattle._finish).
func _finish() -> void:
	var engine := _foe.engine
	var won := engine.outcome == &"won"
	var outcome := engine.take_outcome_state()
	for key: StringName in outcome:
		driver.campaign.set_q(key, outcome[key])
	driver.campaign.log_event(&"battle", _foe.enemy.id, {"won": won})
	var problem := driver.home.host.engine.record_night_outcome(&"won" if won else &"lost")
	if not problem.is_empty():
		push_warning("HllCampaignNight: night outcome not recorded: %s" % problem)
	result.won = won
	result.rounds = engine.round_number
