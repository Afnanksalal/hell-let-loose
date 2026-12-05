class_name HllSession
extends Node
## Phase loop and rhythm score intake, host authoritative.
##
## Node name must be the same on every peer (use "Session"). Call `setup(net)` first.
##
## Phases follow Phase.Id and live in `machine`, an HllPhaseMachine, which validates every
## move. The host advances when every peer is ready or when the optional phase timer
## runs out, and broadcasts the change. A timer that fires after the phase has already
## moved on is a duplicate and changes nothing. `day_index` lives on the CampaignState
## and rises each time RESULT wraps to DAY.
##
## Rhythm scores: the host opens a turn with `begin_turn(turn_id, note_count)`. Each peer
## sends `submit_score(turn_id, accuracy, hit_log)`. A hit_log has one entry per note, in
## order: {"t": seconds since the turn started, "w": weight 0..1}. Accuracy is the mean of
## the weights. The host accepts it only when the log length equals the note count, times
## are non-negative and strictly increasing, and its own recomputed mean is within
## ACCURACY_TOLERANCE of the claim. The recomputed value is what gets stored.
##
## Client drop: a peer that leaves with a turn open is auto-scored AUTO_SCORE for that
## turn. `end_turn` does the same for peers that never answered (timeout).
## Cheer hook: `score_modifier(scores, perfect)` runs on the host just before a turn
## resolves and may edit `scores` in place. `perfect` maps peer id to its share of
## perfect notes (0..1).
##
## Host loss: clients drop all session state and `returned_to_lobby` carries the message
## to show in the lobby.

signal phase_changed(phase: Phase.Id)
signal turn_started(turn_id: int, note_count: int)
signal score_accepted(turn_id: int, peer_id: int, accuracy: float)
signal score_rejected(turn_id: int, peer_id: int, reason: String)
signal turn_resolved(turn_id: int, scores: Dictionary)
signal returned_to_lobby(message: String)

const AUTO_SCORE: float = 0.6
const ACCURACY_TOLERANCE: float = 0.05
const MAX_NOTES: int = 512
## The replicated domain that carries the phase, so a client that missed a move heals.
const PHASE_DOMAIN: StringName = &"phase"
const HOST_LOST_MESSAGE: String = "The host left the game. Back to the lobby."

var net: HllNet
var machine: HllPhaseMachine = HllPhaseMachine.new()
var phase: Phase.Id:
	get:
		return machine.phase
var running: bool:
	get:
		return machine.running
## Seconds before the host force-advances a phase. 0 disables the timer.
var phase_time_limit: float = 0.0
## Host only. Called as `score_modifier.call(scores, perfect)`; see the cheer hook above.
var score_modifier: Callable = Callable()

var _timer: Timer
## The machine serial the running timer was started for.
var _timer_serial: int = 0
## turn_id -> {"notes": int, "expected": Array, "scores": Dictionary, "open": bool}
var _turns: Dictionary = {}


func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timer)
	add_child(_timer)
	machine.phase_changed.connect(_on_machine_changed)


func setup(p_net: HllNet) -> void:
	net = p_net
	net.phase_provider = _phase_for_requests
	net.replication.declare(PHASE_DOMAIN, _check_phase_domain, _phase_domain)
	net.replica_changed.connect(_on_replica_changed)
	net.peers_changed.connect(_check_ready)
	net.peer_joined.connect(_on_peer_joined)
	net.peer_left.connect(_on_peer_left)
	net.host_lost.connect(_on_host_lost)
	net.connected.connect(_on_connected)
	net.state_event.connect(_on_state_event)


func day_index() -> int:
	return net.state.day_index


## Host only: start at DAY of day 0 and clear everyone's ready flag.
func start() -> void:
	if not net.is_host():
		return
	_turns.clear()
	net.set_started(true)
	net.clear_ready()
	machine.start(0)


## Host only: move to the next phase now.
func advance() -> void:
	if not net.is_host():
		return
	machine.advance()


# ---------------------------------------------------------------- scores


## Pure check, so it can be tested without a network. Returns "" when plausible.
static func validate_score(note_count: int, accuracy: Variant, hit_log: Variant) -> String:
	if not _is_number(accuracy) or not is_finite(float(accuracy)):
		return "accuracy is not a number"
	var claimed: float = accuracy
	if claimed < 0.0 or claimed > 1.0:
		return "accuracy out of range"
	if not hit_log is Array:
		return "hit_log is not an array"
	var entries: Array = hit_log
	if entries.size() != note_count:
		return "hit_log length does not match note count"
	var last: float = -1.0
	var total: float = 0.0
	for entry: Variant in entries:
		if not entry is Dictionary or not entry.has("t") or not entry.has("w"):
			return "malformed hit_log entry"
		if not _is_number(entry["t"]) or not _is_number(entry["w"]):
			return "malformed hit_log entry"
		var t: float = entry["t"]
		var w: float = entry["w"]
		if not is_finite(t) or not is_finite(w) or w < 0.0 or w > 1.0:
			return "hit_log value out of range"
		if t < 0.0:
			return "negative timing"
		if t <= last:
			return "timings must increase"
		last = t
		total += w
	var recomputed: float = total / note_count if note_count > 0 else 0.0
	if absf(recomputed - claimed) > ACCURACY_TOLERANCE:
		return "accuracy does not match hit_log"
	return ""


## Share of notes judged perfect (weight 1.0) in a hit_log.
static func perfect_ratio(hit_log: Array) -> float:
	if hit_log.is_empty():
		return 0.0
	var perfect: int = 0
	for entry: Dictionary in hit_log:
		if float(entry["w"]) >= 1.0 - 0.0001:
			perfect += 1
	return float(perfect) / hit_log.size()


## Mean weight of a hit_log, the value the host stores.
static func accuracy_of(hit_log: Array) -> float:
	if hit_log.is_empty():
		return 0.0
	var total: float = 0.0
	for entry: Dictionary in hit_log:
		total += float(entry["w"])
	return total / hit_log.size()


## Host only: open a scoring turn for everyone currently connected.
func begin_turn(turn_id: int, note_count: int) -> bool:
	if not net.is_host() or note_count < 0 or note_count > MAX_NOTES or _turns.has(turn_id):
		return false
	_turns[turn_id] = {
		"notes": note_count,
		"expected": net.peers.keys(),
		"scores": {},
		"perfect": {},
		"open": true,
	}
	net.broadcast_event(&"turn_started", {"turn_id": turn_id, "note_count": note_count})
	return true


func submit_score(turn_id: int, accuracy: float, hit_log: Array) -> void:
	if net.is_host():
		_accept_score(HllNet.HOST_ID, turn_id, accuracy, hit_log)
	elif net.mode == HllNet.Mode.CLIENT:
		rpc_id(HllNet.HOST_ID, "_srv_score", turn_id, accuracy, hit_log)


## Host only: auto-score everyone who has not answered and close the turn.
func end_turn(turn_id: int) -> void:
	if not net.is_host() or not _turns.has(turn_id):
		return
	var turn: Dictionary = _turns[turn_id]
	for id: int in turn["expected"]:
		if not turn["scores"].has(id):
			turn["scores"][id] = AUTO_SCORE
	_resolve(turn_id)


func scores_for(turn_id: int) -> Dictionary:
	return _turns[turn_id]["scores"] if _turns.has(turn_id) else {}


# ---------------------------------------------------------------- internals


static func _is_number(value: Variant) -> bool:
	return value is float or value is int


## The machine moved (or, on a client, the host told it to).
func _on_machine_changed(_from: Phase.Id, to: Phase.Id, day: int) -> void:
	net.state.day_index = day
	if not net.is_host():
		phase_changed.emit(to)
		return
	net.clear_ready()
	phase_changed.emit(to)
	if net.has_remote():
		rpc("_cl_phase", int(to), day)
	net.replication.flush()
	_timer.stop()
	if phase_time_limit > 0.0:
		_timer_serial = machine.serial
		_timer.start(phase_time_limit)


func _on_timer() -> void:
	if net.is_host():
		machine.advance(_timer_serial)


func _check_ready() -> void:
	if net.is_host() and machine.running and net.all_ready():
		advance()


func _on_peer_joined(id: int) -> void:
	if net.is_host() and machine.running and id != HllNet.HOST_ID:
		rpc_id(id, "_cl_phase", int(phase), net.state.day_index)


func _on_peer_left(id: int) -> void:
	if not net.is_host():
		return
	for turn_id: int in _turns.keys():
		var turn: Dictionary = _turns[turn_id]
		if turn["open"] and turn["expected"].has(id) and not turn["scores"].has(id):
			turn["scores"][id] = AUTO_SCORE
			_try_resolve(turn_id)


## A new connection starts a new run, so a stale phase from an earlier game cannot hide the host's.
func _on_connected() -> void:
	machine.reset()


func _on_host_lost() -> void:
	machine.reset()
	_turns.clear()
	_timer.stop()
	returned_to_lobby.emit(HOST_LOST_MESSAGE)


func _on_state_event(kind: StringName, payload: Dictionary) -> void:
	if net.is_host():
		return
	if (
		kind == &"turn_started"
		and payload.get("turn_id") is int
		and payload.get("note_count") is int
	):
		turn_started.emit(payload["turn_id"], payload["note_count"])


func _accept_score(sender: int, turn_id: Variant, accuracy: Variant, hit_log: Variant) -> void:
	if not turn_id is int or not _turns.has(turn_id):
		return
	var turn: Dictionary = _turns[turn_id]
	if not turn["open"] or not turn["expected"].has(sender) or turn["scores"].has(sender):
		return
	var reason := validate_score(turn["notes"], accuracy, hit_log)
	if not reason.is_empty():
		score_rejected.emit(turn_id, sender, reason)
		if sender != HllNet.HOST_ID:
			rpc_id(sender, "_cl_score_rejected", turn_id, reason)
		return
	var verified := accuracy_of(hit_log)
	turn["scores"][sender] = verified
	turn["perfect"][sender] = perfect_ratio(hit_log)
	score_accepted.emit(turn_id, sender, verified)
	_try_resolve(turn_id)


func _try_resolve(turn_id: int) -> void:
	var turn: Dictionary = _turns[turn_id]
	for id: int in turn["expected"]:
		if not turn["scores"].has(id):
			return
	_resolve(turn_id)


func _resolve(turn_id: int) -> void:
	var turn: Dictionary = _turns[turn_id]
	if not turn["open"]:
		return
	turn["open"] = false
	if score_modifier.is_valid():
		score_modifier.call(turn["scores"], turn["perfect"])
	turn_resolved.emit(turn_id, turn["scores"])
	if net.has_remote():
		rpc("_cl_turn_resolved", turn_id, turn["scores"])


@rpc("any_peer", "call_remote", "reliable")
func _srv_score(turn_id: Variant, accuracy: Variant, hit_log: Variant) -> void:
	if not net.is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if net.pid_of(sender) == 0 or not net.admit(sender):
		return
	_accept_score(sender, turn_id, accuracy, hit_log)


@rpc("authority", "call_remote", "reliable")
func _cl_phase(raw_phase: Variant, day: Variant) -> void:
	if net.mode == HllNet.Mode.CLIENT:
		machine.sync(raw_phase, day)


@rpc("authority", "call_remote", "reliable")
func _cl_turn_resolved(turn_id: Variant, scores: Variant) -> void:
	if net.mode == HllNet.Mode.CLIENT and turn_id is int and scores is Dictionary:
		turn_resolved.emit(turn_id, scores)


@rpc("authority", "call_remote", "reliable")
func _cl_score_rejected(turn_id: Variant, reason: Variant) -> void:
	if net.mode == HllNet.Mode.CLIENT and turn_id is int and reason is String:
		score_rejected.emit(turn_id, net.local_id(), reason)


# ---------------------------------------------------------------- phase replication


## Host: restore a checkpoint taken from `machine.to_dict()` (or the replicated phase
## domain) and carry on from the start of that phase. Returns "" or why it was refused;
## nothing changes on a refusal.
func resume_from(data: Dictionary) -> String:
	if not net.is_host():
		return "only the host can resume a game"
	var result := machine.restore(machine_state(data))
	if not result.ok():
		return result.reason
	_turns.clear()
	net.set_started(true)
	_on_machine_changed(machine.phase, machine.phase, machine.day)
	return ""


## The machine's own form of a phase domain (it also records why a game was interrupted).
static func machine_state(domain: Dictionary) -> Dictionary:
	return {
		"phase": domain.get("phase"),
		"day": domain.get("day"),
		"running": domain.get("running"),
		"interrupted": domain.get("interrupted"),
		"reason": "",
	}


func _phase_for_requests() -> int:
	return int(machine.phase) if machine.running and not machine.is_interrupted else -1


func _phase_domain() -> Dictionary:
	return {
		"phase": int(machine.phase),
		"day": machine.day,
		"running": machine.running,
		"interrupted": machine.is_interrupted,
	}


static func phase_domain_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["phase", "day", "running", "interrupted"],
		"fields":
		{
			"phase": {"type": "int", "min": 0, "max": Phase.CYCLE.size() - 1},
			"day": {"type": "int", "min": 0, "max": HllPhaseMachine.MAX_DAY},
			"running": {"type": "bool"},
			"interrupted": {"type": "bool"},
		},
	}


func _check_phase_domain(data: Dictionary) -> String:
	return HllSchema.validate(data, phase_domain_spec())


## A client heals a missed phase change from the replicated copy. `sync` ignores a phase
## the client already holds, so this never announces a phase twice.
func _on_replica_changed(domain: StringName) -> void:
	if domain != PHASE_DOMAIN or net.mode != HllNet.Mode.CLIENT:
		return
	var data := net.replication.data(PHASE_DOMAIN)
	if bool(data.get("running", false)) and not bool(data.get("interrupted", false)):
		machine.sync(data["phase"], data["day"])
