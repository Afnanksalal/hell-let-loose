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
## The defense log is the same kind of log for the enemy's attack, with at most
## `MAX_DEFENSE_NOTES` entries; none means the engine's idle defense. Its length is not
## tied to a chart yet, so the weights are checked but a short log can still be sent.
##
## When the battle ends the host applies `take_outcome_state()` to the campaign through
## `set_q` and sets `battle_rewarded_<id>`, so a retry or a second call cannot reward twice.
## The battle is replicated in the `battle` domain; clients validate it on arrival.

signal round_resolved(round_number: int)
signal finished(outcome: StringName)
## A request was refused. `reason` is an engine reject code or a log check.
signal act_refused(pid: int, reason: String)

const DOMAIN: StringName = &"battle"
const KIND: StringName = &"battle_act"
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
## pid -> seat id (a StringName the engine knows)
var _seats: Dictionary = {}
var _done: bool = false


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


static func view_spec() -> Dictionary:
	var loose := {"type": "value", "max_depth": 4, "max_items": 128, "max_string": 256}
	return {
		"type": "dict",
		"strict": true,
		"required": ["active"],
		"fields":
		{
			"active": {"type": "bool"},
			"id": {"type": "string", "max": 64},
			"round": {"type": "int", "min": 1, "max": HllBattleEngine.MAX_ROUNDS + 1},
			"phase": {"type": "int", "min": 0, "max": 1},
			"outcome": {"type": "string", "max": 16},
			"started_msec": {"type": "int", "min": 0, "max": HllNetCodec.SAFE_INT},
			"deadline_msec": {"type": "int", "min": 0, "max": HllNetCodec.SAFE_INT},
			"fighters": {"type": "dict", "max": 8, "key_max": 64, "values": loose},
			"intent": loose,
			"guarded": {"type": "bool"},
			"guard_open_rounds": {"type": "int", "min": 0, "max": HllBattleEngine.MAX_ROUNDS},
			"submitted": {"type": "array", "max": 8, "items": {"type": "string", "max": 64}},
			"seats":
			{"type": "dict", "max": 8, "key_max": 12, "values": {"type": "string", "max": 64}},
			"log_len": {"type": "int", "min": 0, "max": 100000},
			"log_digest":
			{"type": "int", "min": -HllNetCodec.SAFE_INT, "max": HllNetCodec.SAFE_INT},
			"events": {"type": "array", "max": EVENT_TAIL, "items": loose},
		},
	}


## Registers the domain and the request on this peer. Every peer calls it, so each one
## accepts the same domain; only the host passes an engine to `begin`.
func attach() -> String:
	var problem := net.replication.declare(DOMAIN, _check_view, _view)
	if not problem.is_empty():
		return problem
	var spec := HllActionSpec.with_schema(request_spec())
	spec.require_running = true
	spec.phases = phases
	return net.register_action(KIND, spec, _on_act)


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
	net.replication.flush()
	return ""


## Host: call every frame (or on a timer). Resolves a round once everyone expected has
## acted or the planning window is over, then replicates, and settles the result once.
func tick() -> void:
	if engine == null or _done:
		return
	var round_before := engine.round_number
	if engine.tick(int(clock.call())):
		round_resolved.emit(round_before)
	if engine.phase == HllBattleEngine.Phase.FINISHED:
		_settle()
	net.replication.flush()


func seat_of(pid: int) -> StringName:
	return StringName(_seats.get(pid, &""))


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


# ---------------------------------------------------------------- internals


func _on_act(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var checked := _verify(pid, payload)
	if not String(checked["error"]).is_empty():
		return _refuse(pid, String(checked["error"]))
	var receipt := engine.submit(
		checked["seat"],
		payload["round"],
		StringName(payload["move"]),
		StringName(payload["target"]),
		checked["accuracy"],
		checked["defense"],
		checked["crit"],
		int(clock.call())
	)
	if not receipt.accepted:
		return _refuse(pid, String(receipt.reason))
	# Clients see the verified numbers, not the log they sent.
	payload.erase("hits")
	payload.erase("defense")
	payload["accuracy"] = checked["accuracy"]
	payload["pid"] = pid
	payload["seat"] = String(checked["seat"])
	tick()
	return true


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


func _view() -> Dictionary:
	if engine == null:
		return {"active": false}
	var snap := engine.snapshot()
	var seats: Dictionary = {}
	for pid: int in _seats:
		seats[str(pid)] = String(_seats[pid])
	var tail: Array = engine.event_log.slice(maxi(0, engine.event_log.size() - EVENT_TAIL))
	return {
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
		"submitted": snap["submitted"],
		"seats": seats,
		"log_len": engine.event_log.size(),
		"log_digest": engine.log_digest(),
		"events": tail,
	}
