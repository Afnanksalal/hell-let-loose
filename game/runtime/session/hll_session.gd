class_name HllSession
extends Node
## Phase loop, host authoritative.
##
## Node name must be the same on every peer (use "Session"). Call `setup(net)` first.
##
## Phases follow Phase.Id and live in `machine`, an HllPhaseMachine, which validates every
## move. The host advances when every peer is ready or when the optional phase timer
## runs out, and broadcasts the change. A timer that fires after the phase has already
## moved on is a duplicate and changes nothing. `day_index` lives on the CampaignState
## and rises each time RESULT wraps to DAY.
##
## Rhythm scores are not handled here: a battle takes hit logs through HllNetBattle, which
## uses the log helpers below (accuracy_of, perfect_ratio).
##
## Host loss: clients drop all session state and `returned_to_lobby` carries the message
## to show in the lobby.

signal phase_changed(phase: Phase.Id)
signal returned_to_lobby(message: String)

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
var _timer: Timer
## The machine serial the running timer was started for.
var _timer_serial: int = 0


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
	net.host_lost.connect(_on_host_lost)
	net.connected.connect(_on_connected)


func day_index() -> int:
	return net.state.day_index


## Host only: start at DAY of `day` (0 for a new campaign) and clear everyone's ready flag.
func start(day: int = 0) -> void:
	if not net.is_host():
		return
	net.set_started(true)
	net.clear_ready()
	machine.start(day)


## Host only: move to the next phase now.
func advance() -> void:
	if not net.is_host():
		return
	machine.advance()


# ---------------------------------------------------------------- scores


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


# ---------------------------------------------------------------- internals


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


## A new connection starts a new run, so a stale phase from an earlier game cannot hide the host's.
func _on_connected() -> void:
	machine.reset()


func _on_host_lost() -> void:
	machine.reset()
	_timer.stop()
	returned_to_lobby.emit(HOST_LOST_MESSAGE)


@rpc("authority", "call_remote", "reliable")
func _cl_phase(raw_phase: Variant, day: Variant) -> void:
	if net.mode == HllNet.Mode.CLIENT:
		machine.sync(raw_phase, day)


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
