class_name HllBattleState
extends RefCounted
## What a battle is: the fighters, the enemy's intent and guard, the round, who has
## acted, the event log and the outcome, and what may be read of them. HllBattleEngine,
## which extends it, is what moves it: setup, submissions, rounds and revives.

enum Phase { PLANNING, FINISHED }

const MIN_PARTY := 1
const MAX_PARTY := 6
const MAX_ROUNDS := 60
const MAX_HP := 999
## Planning window per round.
const DEFAULT_ROUND_MSEC := 20000
## One beat of the 120 BPM chart clock. A chart cannot finish faster than this.
const BEAT_MSEC := 500
const REJECT_WRONG_PHASE := &"wrong_phase"
const REJECT_UNKNOWN_ACTOR := &"unknown_actor"
const REJECT_STALE_ROUND := &"stale_round"
const REJECT_FUTURE_ROUND := &"future_round"
const REJECT_LATE := &"late"
const REJECT_BAD_CLOCK := &"bad_clock"
const REJECT_DOWNED := &"downed"
const REJECT_DUPLICATE := &"duplicate"
const REJECT_ILLEGAL_MOVE := &"illegal_move"
const REJECT_BAD_TARGET := &"bad_target"
const REJECT_BAD_ACCURACY := &"bad_accuracy"
const REJECT_TOO_EARLY := &"too_early"
const ERR_PARTY_SIZE := &"party_size"
const ERR_BAD_SEAT := &"bad_seat"
const ERR_DUPLICATE_SEAT := &"duplicate_seat"
const ERR_BAD_ENEMY := &"bad_enemy"
const ERR_UNKNOWN_MOVE := &"unknown_move"
const ERR_UNKNOWN_STATUS := &"unknown_status"
## Scaling by party size: enemy HP and extra enemy attacks per round.
const HP_SCALE_PER_EXTRA_MEMBER := 0.55
const EXTRA_ATTACK_PARTY_STEP := 3
## Defense accuracy assumed for a baby that did not act (idle or away).
const IDLE_DEFENSE := 0.3
## Consecutive idle rounds before a baby is marked away and stops holding the round.
const AWAY_AFTER_IDLE_ROUNDS := 2
const CRIT_MIN_ACCURACY := 0.85
const COMBO_MIN_ACCURACY := 0.4
## The function (rattle upgrade) that makes a team combo stagger the enemy.
const SHOCKWAVE: StringName = &"shockwave"
const CALM_AFTER_ROUNDS := 3
const CALM_HP_FRACTION := 0.2
const REVIVE_MIN_FRACTION := 0.25
## A revive item brings a downed baby back with this share of its max hp.
const ITEM_REVIVE_FRACTION := 0.5
## A downed baby's tantrum draws danger: enemy damage rises per downed baby.
const WAIL_BONUS_PER_DOWNED := 0.1
const WAIL_BONUS_MAX_DOWNED := 3

## The campaign's equipment (D080). Null means none: the base rules apply. Set by the game
## after setup; a replay with the same seed needs the same upgrades to give the same log.
var progress: HllCampaignProgress = null
## What the life stage and the elders do to the fight (D225): diaper bombs, a distraction, the
## elders' healing. Null means nothing. Set by the game with `progress`; a replay with the same
## seed needs the same effects to give the same log.
var life: HllLifeEffects = null
var seed_value: int = 0
## The share of the next enemy attack a mentor's shield takes away (D226); used up by it.
var ward: float = 0.0
var phase: HllBattleState.Phase = HllBattleState.Phase.FINISHED
var outcome: StringName = &""
var round_number: int = 1
var round_started_msec: int = 0
var round_deadline_msec: int = 0
var round_msec: int = DEFAULT_ROUND_MSEC
var intent: HllBattleIntent = null
var event_log: Array[Dictionary] = []
var enemy_id: StringName = &""
var party_size: int = 0
var _rng: HllBattleRng = null
var _fighters: Dictionary = {}
var _roster: Array[StringName] = []
var _enemy: HllEnemy = null
var _moves: Dictionary = {}
var _status_defs: Dictionary = {}
var _combos: Array[HllCombo] = []
var _pending: Dictionary = {}
var _guard_open_rounds: int = 0
var _outcome_applied: bool = false
var _seq: int = 0
## Per-round scratch: moves that landed this round and combos already fired.
var _landed: Array[Dictionary] = []
var _fired: Array[StringName] = []


## True when an owned upgrade adds the function `function_id`.
func has_function(function_id: StringName) -> bool:
	return progress != null and progress.has_function(function_id)


func fighter(id: StringName) -> HllBattleFighter:
	return _fighters.get(id) as HllBattleFighter


func move_data(id: StringName) -> HllMove:
	return _moves.get(id) as HllMove


func party_ids() -> Array[StringName]:
	return _roster.duplicate()


func is_guarded() -> bool:
	return _enemy != null and _enemy.guard_mult < 1.0 and _guard_open_rounds == 0


func guard_open_rounds() -> int:
	return _guard_open_rounds


func has_submitted(actor_id: StringName) -> bool:
	return _pending.has(actor_id)


## Party members the round waits for: alive and not marked away.
func expected_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id in _roster:
		var member: HllBattleFighter = _fighters[id]
		if member.alive() and not member.away:
			ids.append(id)
	return ids


## Moves the actor may submit now. Empty when the actor cannot act.
func legal_moves(actor_id: StringName) -> Array[StringName]:
	var member := fighter(actor_id)
	var out: Array[StringName] = []
	if (
		phase != HllBattleState.Phase.PLANNING
		or member == null
		or member.side != &"party"
		or member.downed
	):
		return out
	for id in member.move_ids:
		if _moves.has(id):
			out.append(id)
	return out


## Targets a move may aim at. Heals may also pick a downed ally to revive them.
func legal_targets(actor_id: StringName, move_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if not legal_moves(actor_id).has(move_id):
		return out
	var move: HllMove = _moves[move_id]
	match move.target:
		HllMove.Target.SELF:
			out.append(actor_id)
		HllMove.Target.ENEMY:
			if fighter(enemy_id).alive():
				out.append(enemy_id)
		HllMove.Target.ALLY:
			for id in _roster:
				var ally: HllBattleFighter = _fighters[id]
				if ally.alive() or move.kind == HllMove.Kind.HEAL:
					out.append(id)
	return out


## Everything the host may need to render or replicate, as plain values.
func snapshot() -> Dictionary:
	var fighters := {}
	for id: StringName in _fighters:
		fighters[id] = (_fighters[id] as HllBattleFighter).to_dict()
	return {
		"seed": seed_value,
		"phase": phase,
		"outcome": outcome,
		"round": round_number,
		"deadline_msec": round_deadline_msec,
		"fighters": fighters,
		"intent": intent.to_dict() if intent != null else {},
		"guarded": is_guarded(),
		"guard_open_rounds": _guard_open_rounds,
		"submitted": _pending.keys(),
	}


## Stable digest of the event log, for comparing two runs.
func log_digest() -> int:
	return JSON.stringify(event_log).hash()


## The state outcome to record on the campaign after the battle ends.
## Empty while the battle runs. Apply once; later calls return an empty dict.
func take_outcome_state() -> Dictionary:
	if phase != HllBattleState.Phase.FINISHED or outcome == &"" or _outcome_applied:
		return {}
	_outcome_applied = true
	return {&"night_won": outcome == &"won", &"night_lost": outcome == &"lost"}


func result() -> Dictionary:
	var survivors: Array[StringName] = []
	var downed: Array[StringName] = []
	for id in _roster:
		if (_fighters[id] as HllBattleFighter).alive():
			survivors.append(id)
		else:
			downed.append(id)
	return {
		"outcome": outcome,
		"rounds": round_number,
		"survivors": survivors,
		"downed": downed,
		"enemy_hp": fighter(enemy_id).hp,
		"digest": log_digest(),
	}


static func _outcome_of(fighters: Dictionary) -> StringName:
	var enemy_alive := false
	var party_alive := false
	for id: StringName in fighters:
		var member: HllBattleFighter = fighters[id]
		if not member.alive():
			continue
		if member.side == &"enemy":
			enemy_alive = true
		else:
			party_alive = true
	if not enemy_alive:
		return &"won"
	if not party_alive:
		return &"lost"
	return &""


## Returns a list of broken invariants. Empty means the state is consistent.
func check_invariants() -> Array[String]:
	var problems: Array[String] = []
	for id: StringName in _fighters:
		var member: HllBattleFighter = _fighters[id]
		if member.hp < 0 or member.hp > member.max_hp:
			problems.append("%s hp %d outside 0..%d" % [id, member.hp, member.max_hp])
		if member.downed != (member.hp == 0):
			problems.append("%s downed flag disagrees with hp %d" % [id, member.hp])
		if member.downed and not member.statuses.is_empty():
			problems.append("%s is downed but carries statuses" % id)
		for sid: StringName in member.statuses:
			var turns := int(member.statuses[sid])
			var def := _status_defs.get(sid) as HllStatus
			if def == null or turns < 1 or turns > maxi(def.turns, def.max_turns):
				problems.append("%s status %s has bad duration %d" % [id, sid, turns])
	if phase == HllBattleState.Phase.PLANNING and HllBattleState._outcome_of(_fighters) != &"":
		problems.append("battle should have ended")
	if phase == HllBattleState.Phase.FINISHED and outcome == &"":
		problems.append("finished without an outcome")
	if _pending.size() > _roster.size():
		problems.append("more pending actions than seats")
	return problems
