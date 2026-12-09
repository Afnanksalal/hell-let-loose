class_name HllNetBattle
extends RefCounted
## Host-authoritative battle over the network. The host runs one HllBattleEngine. Each
## player owns one seat. A client plays its rhythm chart and sends what happened (a hit
## log, one entry per note); it never sends an accuracy or a crit as fact.
##
## What the host does with a `battle_act` request:
## 1. HllNet checks the schema, the size, the rate, the session phase and the request id.
## 2. The seat comes from the sender's player id, not from the payload, so a player can
##    only act for its own seat, also after a reconnect.
## 3. The hit log must have one entry per note of the move's chart; times must rise, each
##    time must be possible (not before the note could be played, not later than the host
##    clock allows); every weight is in 0..1. An optional `accuracy` claim must match the
##    log within `HllSession.ACCURACY_TOLERANCE`, or the request is refused as a cheat.
## 4. The host computes the accuracy from the log, derives the crit from it (a full combo
##    with at least `HllRhythmJudge.CRIT_PERFECT_RATIO` perfect notes and accuracy at
##    `HllBattleEngine.CRIT_MIN_ACCURACY`), and passes both to `HllBattleEngine.submit`,
##    with the host clock as `now_msec`.
##
## A move that is not played as a rhythm chart is a fight sequence (attle_seq). The host plans
## its kind and seed itself (sequence_plan_for, from sequence_seed, the round, the seat and the
## move), so a client cannot pick an easier one. The client sends the sequence's input log;
## the host replays it (HllSequenceReplay) and takes the replay's score as the accuracy.
##
## The defense log is the same kind of log for the enemy's attack, with at most
## `MAX_DEFENSE_NOTES` entries; none means the engine's idle defense. Its length is not
## tied to a chart yet, so the weights are checked but a short log can still be sent.
##
## Free actions and helpers:
## - `battle_bottle` wakes a downed friend with the seat's warm bottle (the host's item
##   ledger `items`, through `HllBattleItems.revive`). It costs no turn: the seat still
##   acts, and it can only be asked for before the seat has acted this round.
## - `battle_cheer` is a helper's hit log for the round's defense chart. A helper is a
##   player without a seat. `cheer_modifier` (host) lifts the accuracy of each seat's
##   action by what the helpers' perfect notes have earned so far this round.
## - A seat whose player is not connected is marked away at once (`tick`), so the round
##   stops waiting for it. It comes back by acting again.
##
## When the battle ends the host applies `take_outcome_state()` to the campaign through
## `set_q` and sets `battle_rewarded_<id>`, so a retry or a second call cannot reward twice.
## The battle is replicated in the `battle` domain; clients validate it on arrival.

signal round_resolved(round_number: int)
signal finished(outcome: StringName)
## A request was refused. `reason` is an engine reject code or a log check.
signal act_refused(pid: int, reason: String)
## The host accepted a seat's action (before the round resolves).
signal act_accepted(pid: int, seat: StringName, move_id: StringName)

const DOMAIN: StringName = &"battle"
const KIND: StringName = &"battle_act"
const BOTTLE_KIND: StringName = &"battle_bottle"
const CHEER_KIND: StringName = &"battle_cheer"
## A move played as a fight sequence other than the rhythm chart (see HllSequenceDirector).
const SEQUENCE_KIND: StringName = &"battle_seq"
const MAX_DEFENSE_NOTES: int = 16
## How far ahead of the host clock a hit time may be.
const TIME_SLACK_SEC: float = 0.25
const EVENT_TAIL: int = 24
const REWARD_FLAG_PREFIX: String = "battle_rewarded_"
const SECONDS_PER_BEAT: float = HllBattleEngine.BEAT_MSEC / 1000.0

var engine: HllBattleEngine = null
var net: HllNet
var battle_id: StringName = &""
## The session phases a battle action is accepted in.
var phases: Array[int] = [Phase.Id.NIGHT]
## `func() -> int` (msec). It must be the clock the engine was set up with.
var clock: Callable
## Host: where the seats' warm bottles are. Without it a bottle request is refused.
var items: HllItemLedger = null
## Host: `func(accuracy: float, perfect: Dictionary) -> float`. `perfect` maps each
## cheering helper's player id to its share of perfect notes this round. Returns the
## accuracy to use (the result is clamped to 0..1).
var cheer_modifier: Callable = Callable()
## Host: the seed the fight sequences of this battle are planned from. It is replicated, so a
## client plans the same sequence for a move as the host does.
var sequence_seed: int = 0
## Host: what the save has seen, updated with every accepted sequence. Optional.
var sequence_history: HllSequenceHistory = null
## Host: the night's foe. A boss is ticked through it, names the sequence kind of each round and
## is described in the view (see HllFoe). Optional: without one the engine is ticked directly.
var foe: HllFoe = null
## pid -> seat id (a StringName the engine knows)
var _seats: Dictionary = {}
var _done: bool = false
## helper pid -> {"round": int, "perfect": float}
var _cheers: Dictionary = {}
var _revive_serial: int = 0


func _init(p_net: HllNet, p_clock: Callable) -> void:
	net = p_net
	clock = p_clock


static func hit_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["t", "w"],
		"fields":
		{
			"t": {"type": "number", "min": 0.0, "max": 3600.0},
			"w": {"type": "number", "min": 0.0, "max": 1.0},
		},
	}


static func request_spec() -> Dictionary:
	var id := {"type": "string", "pattern": HllItemLedger.ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required": ["round", "move", "target", "hits"],
		"fields":
		{
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS},
			"move": id,
			"target": id,
			"hits": {"type": "array", "max": HllSession.MAX_NOTES, "items": hit_spec()},
			"defense": {"type": "array", "max": MAX_DEFENSE_NOTES, "items": hit_spec()},
			"accuracy": {"type": "number", "min": 0.0, "max": 1.0},
		},
	}


static func sequence_spec() -> Dictionary:
	var id := {"type": "string", "pattern": HllItemLedger.ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required": ["round", "move", "target", "kind", "events"],
		"fields":
		{
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS},
			"move": id,
			"target": id,
			"kind": {"type": "string", "pattern": HllSequenceRegistry.ID_PATTERN},
			"events": HllFightSequence.wire_spec(),
			"defense": {"type": "array", "max": MAX_DEFENSE_NOTES, "items": hit_spec()},
			"score": {"type": "number", "min": 0.0, "max": 1.0},
		},
	}


static func bottle_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["round", "target"],
		"fields":
		{
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS},
			"target": {"type": "string", "pattern": HllItemLedger.ID_PATTERN},
		},
	}


static func cheer_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["round", "hits"],
		"fields":
		{
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS},
			"hits": {"type": "array", "max": HllSession.MAX_NOTES, "items": hit_spec()},
		},
	}


static func view_spec() -> Dictionary:
	var loose := {"type": "value", "max_depth": 4, "max_items": 128, "max_string": 256}
	var id := {"type": "string", "max": 64}
	return {
		"type": "dict",
		"strict": true,
		"required": ["active"],
		"fields":
		{
			"active": {"type": "bool"},
			"id": id,
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS + 1},
			"phase": {"type": "int", "min": 0, "max": 1},
			"outcome": {"type": "string", "max": 16},
			"started_msec": {"type": "int", "min": 0, "max": HllNetCodec.SAFE_INT},
			"deadline_msec": {"type": "int", "min": 0, "max": HllNetCodec.SAFE_INT},
			"fighters": {"type": "dict", "max": 8, "key_max": 64, "values": loose},
			"intent": loose,
			"guarded": {"type": "bool"},
			"guard_open_rounds": {"type": "int", "min": 0, "max": HllBattleEngine.MAX_ROUNDS},
			"seq_seed": {"type": "int", "min": 0, "max": HllNetCodec.SAFE_INT},
			"foe": HllFoe.view_spec(),
			"submitted": {"type": "array", "max": 8, "items": id},
			"seats": {"type": "dict", "max": 8, "key_max": 12, "values": id},
			"legal":
			{
				"type": "dict",
				"max": 8,
				"key_max": 64,
				"values": {"type": "array", "max": 16, "items": id},
			},
			"bottles": {"type": "dict", "max": 8, "key_max": 64, "values": id},
			"log_len": {"type": "int", "min": 0, "max": 100000},
			"log_digest":
			{"type": "int", "min": -HllNetCodec.SAFE_INT, "max": HllNetCodec.SAFE_INT},
			"events": {"type": "array", "max": EVENT_TAIL, "items": loose},
		},
	}


## Registers the domain and the requests on this peer. Every peer calls it, so each one
## accepts the same domain; only the host passes an engine to `begin`. Calling it again
## (a new battle) replaces the earlier registration.
func attach() -> String:
	var problem := net.replication.declare(DOMAIN, _check_view, view)
	if not problem.is_empty():
		return problem
	for entry: Array in [
		[KIND, request_spec(), _on_act],
		[BOTTLE_KIND, bottle_spec(), _on_bottle],
		[CHEER_KIND, cheer_spec(), _on_cheer],
		[SEQUENCE_KIND, sequence_spec(), _on_sequence],
	]:
		var spec := HllActionSpec.with_schema(entry[1])
		spec.require_running = true
		spec.phases = phases
		problem = net.register_action(entry[0], spec, entry[2])
		if not problem.is_empty():
			return problem
	return ""


## Host: start a battle. `seats` maps a player id to the engine seat that player controls.
## Returns "" or why it was refused (no engine, an unknown player, two players on a seat).
func begin(p_engine: HllBattleEngine, seats: Dictionary, p_battle_id: StringName) -> String:
	if not net.is_host():
		return "only the host runs a battle"
	if p_engine == null or p_engine.phase != HllBattleEngine.Phase.PLANNING:
		return "the engine is not ready"
	var id_spec := {"type": "string", "pattern": HllItemLedger.ID_PATTERN}
	if not HllSchema.validate(String(p_battle_id), id_spec).is_empty():
		return "battle id is not lower snake case"
	var used: Dictionary = {}
	for pid: int in seats:
		var seat := StringName(seats[pid])
		if not net.roster.ids().has(pid):
			return "player %d is not in the game" % pid
		if p_engine.fighter(seat) == null or used.has(seat):
			return "seat %s is unknown or taken twice" % seat
		used[seat] = true
	engine = p_engine
	battle_id = p_battle_id
	_seats = seats.duplicate()
	_done = false
	_cheers.clear()
	net.replication.flush()
	return ""


## Host: call every frame (or on a timer). Marks the seats of absent players away,
## resolves a round once everyone expected has acted or the planning window is over,
## then replicates, and settles the result once.
func tick() -> void:
	if engine == null or _done:
		return
	_mark_absent()
	var round_before := engine.round_number
	var now := int(clock.call())
	if foe.tick(now) if foe != null else engine.tick(now):
		round_resolved.emit(round_before)
	if engine.phase == HllBattleEngine.Phase.FINISHED:
		_settle()
	net.replication.flush()


func seat_of(pid: int) -> StringName:
	return StringName(_seats.get(pid, &""))


## True once the battle has ended and its result was applied.
func is_done() -> bool:
	return _done


## What a client sends: the hit log of one move. Weights come from HllRhythmJudge.
func request_act(
	round_number: int, move_id: StringName, target_id: StringName, hits: Array, defense: Array = []
) -> bool:
	var payload: Dictionary = {
		"round": round_number, "move": String(move_id), "target": String(target_id), "hits": hits
	}
	if not defense.is_empty():
		payload["defense"] = defense
	return net.request_action(KIND, payload)


## What a seat sends to wake a downed friend with its bottle.
func request_bottle(round_number: int, target_id: StringName) -> bool:
	return net.request_action(BOTTLE_KIND, {"round": round_number, "target": String(target_id)})


## What a helper (a player without a seat) sends: its hit log of the round's defense chart.
func request_cheer(round_number: int, hits: Array) -> bool:
	return net.request_action(CHEER_KIND, {"round": round_number, "hits": hits})


## What a client sends for a move played as a fight sequence: the sequence's input log, in
## the compact wire form (a request may be 8 KB at most).
## The host knows which kind the move gets (sequence_plan_for) and replays the log.
func request_sequence(
	round_number: int,
	move_id: StringName,
	target_id: StringName,
	kind: StringName,
	events: Array,
	defense: Array = []
) -> bool:
	var sequence := HllSequenceRegistry.create(kind)
	if sequence == null:
		return false
	var payload: Dictionary = {
		"round": round_number,
		"move": String(move_id),
		"target": String(target_id),
		"kind": String(kind),
		"events": HllFightSequence.pack_events(events, sequence.actions()),
	}
	if not defense.is_empty():
		payload["defense"] = defense
	return net.request_action(SEQUENCE_KIND, payload)


## The plan of the fight sequence for a seat's move, the same on every peer.
## Returns {} when the move is unknown here.
func sequence_plan_for(seat: StringName, move_id: StringName, round_number: int) -> Dictionary:
	var move := HllBattleData.move(move_id)
	if move == null:
		return {}
	var plan := HllSequenceDirector.plan_for_seat(
		sequence_seed & 0x7FFFFFFF, round_number, seat, int(move.kind)
	)
	return foe.shape_plan(plan, round_number) if foe != null else plan


## The number of notes a move's chart has in a round (what the hit log must match).
func expected_notes(move_id: StringName, round_number: int) -> int:
	var move := engine.move_data(move_id) if engine != null else null
	return HllBattleData.chart_for(move, round_number).size() if move != null else -1


## Pure check of a hit log against a chart. `chart` is the move's notes ({"beat", "lane"});
## `elapsed_sec` is how long the round has run on the host clock. Returns "" or the problem.
static func check_hits(chart: Array, hits: Array, elapsed_sec: float) -> String:
	if hits.size() != chart.size():
		return "hit log does not match the chart"
	var beats: Array[float] = []
	for note: Dictionary in chart:
		beats.append(float(note["beat"]))
	beats.sort()
	var last: float = -1.0
	for i in hits.size():
		var entry: Dictionary = hits[i]
		var t: float = float(entry["t"])
		if t <= last:
			return "timings must increase"
		if t < beats[i] * SECONDS_PER_BEAT - HllRhythmJudge.OK_SEC:
			return "a hit came before its note"
		last = t
	if last > elapsed_sec + TIME_SLACK_SEC:
		return "a hit is later than the round has run"
	return ""


## True for a full combo (no miss) with enough perfect notes and a high accuracy.
static func derive_crit(hits: Array) -> bool:
	if hits.is_empty():
		return false
	var misses: int = 0
	for entry: Dictionary in hits:
		if float(entry["w"]) <= 0.0:
			misses += 1
	return (
		misses == 0
		and HllSession.accuracy_of(hits) >= HllBattleEngine.CRIT_MIN_ACCURACY
		and HllSession.perfect_ratio(hits) >= HllRhythmJudge.CRIT_PERFECT_RATIO
	)


## The replicated view of the battle: what the host publishes and what clients render.
func view() -> Dictionary:
	if engine == null:
		return {"active": false}
	var snap := engine.snapshot()
	var seats: Dictionary = {}
	var legal: Dictionary = {}
	var bottles: Dictionary = {}
	for pid: int in _seats:
		var seat := StringName(_seats[pid])
		seats[str(pid)] = String(seat)
		legal[String(seat)] = engine.legal_moves(seat)
		var bottle := HllBattleItems.bottle_of(items, seat) if items != null else &""
		if bottle != &"":
			bottles[String(seat)] = String(bottle)
	var tail: Array = engine.event_log.slice(maxi(0, engine.event_log.size() - EVENT_TAIL))
	var out := {
		"active": true,
		"id": String(battle_id),
		"round": engine.round_number,
		"phase": int(engine.phase),
		"outcome": String(engine.outcome),
		"started_msec": engine.round_started_msec,
		"deadline_msec": engine.round_deadline_msec,
		"fighters": snap["fighters"],
		"intent": snap["intent"],
		"guarded": snap["guarded"],
		"guard_open_rounds": snap["guard_open_rounds"],
		"seq_seed": sequence_seed & 0x7FFFFFFF,
		"submitted": snap["submitted"],
		"seats": seats,
		"legal": legal,
		"bottles": bottles,
		"log_len": engine.event_log.size(),
		"log_digest": engine.log_digest(),
		"events": tail,
	}
	if foe != null and foe.is_boss():
		out["foe"] = foe.view()
	return out


# ---------------------------------------------------------------- internals


func _on_act(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var checked := _verify(pid, payload)
	if not String(checked["error"]).is_empty():
		return _refuse(pid, String(checked["error"]))
	return _submit_checked(pid, payload, checked)


## A move played as a fight sequence. The host plans the sequence itself, so the client
## cannot pick an easier kind, replays the log and takes the score of the replay.
func _on_sequence(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var checked := _verify_sequence(pid, payload)
	if not String(checked["error"]).is_empty():
		return _refuse(pid, String(checked["error"]))
	var result: Variant = _submit_checked(pid, payload, checked)
	if result is bool and bool(result) and sequence_history != null:
		HllSequenceDirector.record(sequence_history, checked["kind"], int(checked["pattern_key"]))
	return result


## The part of an action both kinds share: the helpers' cheer, the engine, what clients see.
func _submit_checked(pid: int, payload: Dictionary, checked: Dictionary) -> Variant:
	var accuracy: float = checked["accuracy"]
	var perfect := _cheer_this_round()
	if cheer_modifier.is_valid() and not perfect.is_empty():
		accuracy = clampf(float(cheer_modifier.call(accuracy, perfect)), 0.0, 1.0)
	var receipt := engine.submit(
		checked["seat"],
		payload["round"],
		StringName(payload["move"]),
		StringName(payload["target"]),
		accuracy,
		checked["defense"],
		checked["crit"],
		int(clock.call())
	)
	if not receipt.accepted:
		return _refuse(pid, String(receipt.reason))
	# Clients see the verified numbers, not the log they sent.
	for key: String in ["hits", "defense", "events"]:
		payload.erase(key)
	payload["accuracy"] = accuracy
	payload["pid"] = pid
	payload["seat"] = String(checked["seat"])
	act_accepted.emit(pid, checked["seat"], StringName(payload["move"]))
	tick()
	return true


## A seat's free action: its warm bottle wakes a downed friend.
func _on_bottle(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var seat := seat_of(pid)
	var problem := ""
	if engine == null or _done:
		problem = "no battle is running"
	elif seat == &"":
		problem = "you have no seat in this battle"
	elif items == null:
		problem = "there are no items in this battle"
	elif int(payload["round"]) != engine.round_number:
		problem = String(HllBattleEngine.REJECT_STALE_ROUND)
	elif engine.has_submitted(seat):
		problem = "you have already acted this round"
	if problem.is_empty():
		_revive_serial += 1
		var request := StringName("revive_%d_%d" % [engine.round_number, _revive_serial])
		problem = HllBattleItems.revive(items, engine, seat, StringName(payload["target"]), request)
	if not problem.is_empty():
		return _refuse(pid, problem)
	payload["pid"] = pid
	payload["seat"] = String(seat)
	net.replication.flush()
	return true


## A helper's log of the defense chart. It counts for the round it was played in.
func _on_cheer(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var problem := ""
	var defense: HllMove = null
	if engine != null:
		defense = (
			foe.defense_move(engine.intent.to_dict())
			if foe != null
			else HllBattleView.defense_move(
				engine.intent.to_dict(), HllBattleData.enemy(engine.enemy_id)
			)
		)
	if engine == null or _done:
		problem = "no battle is running"
	elif seat_of(pid) != &"":
		problem = "a fighter does not cheer"
	elif int(payload["round"]) != engine.round_number:
		problem = String(HllBattleEngine.REJECT_STALE_ROUND)
	elif defense == null:
		problem = "there is nothing to defend against"
	elif _cheers.has(pid) and int(_cheers[pid]["round"]) == engine.round_number:
		problem = String(HllBattleEngine.REJECT_DUPLICATE)
	else:
		var hits: Array = payload["hits"]
		var chart := HllBattleData.chart_for(defense, engine.round_number)
		var elapsed: float = float(int(clock.call()) - engine.round_started_msec) / 1000.0
		problem = check_hits(chart, hits, elapsed)
		if problem.is_empty():
			_cheers[pid] = {"round": engine.round_number, "perfect": HllSession.perfect_ratio(hits)}
	if not problem.is_empty():
		return _refuse(pid, problem)
	payload.erase("hits")
	payload["pid"] = pid
	return true


## Helper pid -> share of perfect notes, for the round now open.
func _cheer_this_round() -> Dictionary:
	var out: Dictionary = {}
	for pid: int in _cheers:
		if int(_cheers[pid]["round"]) == engine.round_number:
			out[pid] = float(_cheers[pid]["perfect"])
	return out


## Seats whose player has left (or lost its slot) stop holding the round.
func _mark_absent() -> void:
	for pid: int in _seats:
		if net.roster.peer_of(pid) == 0:
			engine.mark_away(StringName(_seats[pid]))


## Checks a request against everything the host knows. On success `error` is "" and the
## dictionary carries the seat and the numbers the host computed itself.
func _verify(pid: int, payload: Dictionary) -> Dictionary:
	var out := {"error": "", "seat": &"", "accuracy": 0.0, "defense": 0.0, "crit": false}
	var seat := seat_of(pid)
	var move := engine.move_data(StringName(payload["move"])) if engine != null else null
	if engine == null or _done:
		out["error"] = "no battle is running"
	elif seat == &"":
		out["error"] = "you have no seat in this battle"
	elif move == null:
		out["error"] = String(HllBattleEngine.REJECT_ILLEGAL_MOVE)
	if not String(out["error"]).is_empty():
		return out
	var hits: Array = payload["hits"]
	var chart := HllBattleData.chart_for(move, int(payload["round"]))
	var elapsed: float = float(int(clock.call()) - engine.round_started_msec) / 1000.0
	out["error"] = check_hits(chart, hits, elapsed)
	var accuracy := HllSession.accuracy_of(hits)
	if String(out["error"]).is_empty() and payload.has("accuracy"):
		if absf(float(payload["accuracy"]) - accuracy) > HllSession.ACCURACY_TOLERANCE:
			out["error"] = "accuracy does not match the hit log"
	var defense: Array = payload.get("defense", [])
	out["seat"] = seat
	out["accuracy"] = accuracy
	out["crit"] = derive_crit(hits)
	out["defense"] = (
		HllSession.accuracy_of(defense) if not defense.is_empty() else HllBattleEngine.IDLE_DEFENSE
	)
	return out


## Checks a sequence request. On success error is "" and the dictionary carries the seat
## and the numbers of the host's replay.
func _verify_sequence(pid: int, payload: Dictionary) -> Dictionary:
	var out := {
		"error": "",
		"seat": &"",
		"accuracy": 0.0,
		"defense": 0.0,
		"crit": false,
		"kind": &"",
		"pattern_key": 0
	}
	var seat := seat_of(pid)
	var move := engine.move_data(StringName(payload["move"])) if engine != null else null
	if engine == null or _done:
		out["error"] = "no battle is running"
	elif seat == &"":
		out["error"] = "you have no seat in this battle"
	elif move == null:
		out["error"] = String(HllBattleEngine.REJECT_ILLEGAL_MOVE)
	if not String(out["error"]).is_empty():
		return out
	var plan := sequence_plan_for(seat, StringName(payload["move"]), int(payload["round"]))
	if plan.is_empty() or StringName(plan["kind"]) == HllRhythmSequence.KIND:
		out["error"] = "this move is played as a rhythm chart"
	elif StringName(payload["kind"]) != StringName(plan["kind"]):
		out["error"] = "wrong sequence kind for this move"
	if not String(out["error"]).is_empty():
		return out
	var elapsed: float = float(int(clock.call()) - engine.round_started_msec) / 1000.0
	var replay := HllSequenceReplay.verify_wire(
		StringName(plan["kind"]),
		int(plan["seed"]),
		float(plan["difficulty"]),
		HllSequenceDirector.party_for(seat),
		payload["events"],
		elapsed,
		float(payload.get("score", -1.0))
	)
	if not bool(replay["ok"]):
		out["error"] = String(replay["error"])
		return out
	var defense: Array = payload.get("defense", [])
	out["seat"] = seat
	out["kind"] = plan["kind"]
	out["pattern_key"] = replay["pattern_key"]
	out["accuracy"] = HllSequenceReplay.accuracy_for(float(replay["score"]))
	out["crit"] = bool(replay["crit"])
	out["defense"] = (
		HllSession.accuracy_of(defense) if not defense.is_empty() else HllBattleEngine.IDLE_DEFENSE
	)
	return out


func _refuse(pid: int, reason: String) -> String:
	act_refused.emit(pid, reason)
	return reason


## Applies the outcome to the campaign once, however many times it is reached.
func _settle() -> void:
	_done = true
	var flag := StringName(REWARD_FLAG_PREFIX + String(battle_id))
	if not net.state.has_flag(flag):
		var outcome_state := engine.take_outcome_state()
		for key: StringName in outcome_state:
			net.state.set_q(key, outcome_state[key])
		net.state.set_q(flag, true)
	finished.emit(engine.outcome)


func _check_view(data: Dictionary) -> String:
	return HllSchema.validate(data, view_spec())


## True for the request kinds the battle host answers (a chart, a sequence, a bottle).
static func is_battle_request(kind: StringName) -> bool:
	return kind == KIND or kind == SEQUENCE_KIND or kind == BOTTLE_KIND
