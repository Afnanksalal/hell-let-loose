class_name HllPhaseMachine
extends RefCounted
## The authoritative phase of a game. It holds no nodes and reads no clock, so
## scenes only present what it reports.
##
## Moves are checked in this order: running, interruption, a valid target, the
## requester's serial, the allowed edges, then the guards. A request that the
## machine already satisfied (same request id, an older serial, or a target that is
## the current phase) is a DUPLICATE: it succeeds and changes nothing. A request
## made against a serial the machine has not reached is refused.
##
## `serial` counts the changes made since the machine started. A requester reads it
## with the state it acted on and sends it back, so two requests made from the same
## phase can only move the game once. It is local to one machine; it is not sent
## over the network.
##
## An interruption (a player left, the game was abandoned) freezes the machine at its
## last boundary. Nothing moves until `resume`, which reports the phase to restart.

signal phase_changed(from: Phase.Id, to: Phase.Id, day: int)
signal interrupted(reason: StringName)
signal resumed(phase: Phase.Id, day: int)

enum Code {
	APPLIED,
	DUPLICATE,
	NOT_RUNNING,
	INTERRUPTED,
	INVALID_TARGET,
	INVALID_SERIAL,
	NOT_ALLOWED,
	GUARD_FAILED,
}

const ANY_SERIAL: int = -1
const MAX_DAY: int = 100000
## Request ids remembered for duplicate detection.
const RECENT_LIMIT: int = 64
const MAX_REASON_LENGTH: int = 64
## Phase -> the phases it may move to. SUNSET may skip the night (caught in bed).
const EDGES: Dictionary = {
	Phase.Id.DAY: [Phase.Id.SUNSET],
	Phase.Id.SUNSET: [Phase.Id.NIGHT, Phase.Id.DAWN],
	Phase.Id.NIGHT: [Phase.Id.DAWN],
	Phase.Id.DAWN: [Phase.Id.RESULT],
	Phase.Id.RESULT: [Phase.Id.DAY],
}

var phase: Phase.Id = Phase.Id.DAY
var day: int = 0
var serial: int = 0
var running: bool = false
var is_interrupted: bool = false
var interrupt_reason: StringName = &""
## When false the owner keeps the day counter and the machine never changes `day`.
var counts_days: bool = true

var _guards: Dictionary = {}
var _recent: Array[StringName] = []


## What a request did. `phase`, `day` and `serial` describe the machine afterwards.
class Outcome:
	extends RefCounted
	var code: HllPhaseMachine.Code = HllPhaseMachine.Code.APPLIED
	var reason: String = ""
	var phase: Phase.Id = Phase.Id.DAY
	var day: int = 0
	var serial: int = 0

	## True when the machine is where the requester wanted it.
	func ok() -> bool:
		return code == HllPhaseMachine.Code.APPLIED or code == HllPhaseMachine.Code.DUPLICATE

	func applied() -> bool:
		return code == HllPhaseMachine.Code.APPLIED


func _init(p_counts_days: bool = true) -> void:
	counts_days = p_counts_days


## Begins a run at DAY of `first_day`. Starting again restarts the run.
func start(first_day: int = 0) -> Outcome:
	if first_day < 0 or first_day > MAX_DAY:
		return _outcome(Code.INVALID_TARGET, "day out of range")
	var from := phase
	running = true
	is_interrupted = false
	interrupt_reason = &""
	phase = Phase.Id.DAY
	day = first_day
	serial = 1
	_recent.clear()
	phase_changed.emit(from, phase, day)
	return _outcome(Code.APPLIED)


## Stops the run and forgets it. `day` is kept so a lobby can show where it ended.
func reset() -> void:
	running = false
	is_interrupted = false
	interrupt_reason = &""
	phase = Phase.Id.DAY
	serial = 0
	_recent.clear()


## Adds a rule for the move from `from` to `to`. A guard takes a context dictionary
## ({from, to, day}) and returns "" to allow the move or the reason to refuse it.
func add_guard(from: Phase.Id, to: Phase.Id, guard: Callable) -> void:
	var key := _edge_key(from, to)
	if not _guards.has(key):
		_guards[key] = []
	(_guards[key] as Array).append(guard)


func clear_guards() -> void:
	_guards.clear()


## Moves to the phase that follows the current one.
func advance(expected_serial: int = ANY_SERIAL, request_id: StringName = &"") -> Outcome:
	return request(Phase.next(phase), expected_serial, request_id)


## Moves to `target`. See the class comment for the order of checks.
func request(
	target: int, expected_serial: int = ANY_SERIAL, request_id: StringName = &""
) -> Outcome:
	if request_id != &"" and _recent.has(request_id):
		return _outcome(Code.DUPLICATE, "request already handled")
	var refusal := _check(target, expected_serial)
	if refusal != null:
		return refusal
	var to := target as Phase.Id
	var from := phase
	if counts_days and from == Phase.Id.RESULT and to == Phase.Id.DAY:
		day += 1
	phase = to
	serial += 1
	if request_id != &"":
		_recent.append(request_id)
		if _recent.size() > RECENT_LIMIT:
			_recent.pop_front()
	phase_changed.emit(from, to, day)
	return _outcome(Code.APPLIED)


## Applies the host's phase on a client. The host is authoritative, so any phase is
## accepted, but it must name a real phase and a day in range. The first call
## starts the run; later calls that change nothing are DUPLICATE and emit nothing.
func sync(target: Variant, new_day: Variant) -> Outcome:
	if not Phase.is_valid(target):
		return _outcome(Code.INVALID_TARGET, "not a phase")
	if not new_day is int or new_day < 0 or new_day > MAX_DAY:
		return _outcome(Code.INVALID_TARGET, "day out of range")
	var to := (target as int) as Phase.Id
	if running and not is_interrupted and phase == to and day == new_day:
		return _outcome(Code.DUPLICATE, "already in this phase")
	var from := phase
	running = true
	is_interrupted = false
	interrupt_reason = &""
	phase = to
	day = new_day
	serial += 1
	phase_changed.emit(from, to, day)
	return _outcome(Code.APPLIED)


## Freezes the machine at its current boundary. Returns false when it was not
## running or is already frozen (the first reason is kept).
func interrupt(reason: StringName) -> bool:
	if not running or is_interrupted:
		return false
	is_interrupted = true
	interrupt_reason = StringName(String(reason).left(MAX_REASON_LENGTH))
	interrupted.emit(interrupt_reason)
	return true


## Unfreezes the machine. `resumed` names the phase to restart from its beginning.
func resume() -> Outcome:
	if not running:
		return _outcome(Code.NOT_RUNNING, "not running")
	if not is_interrupted:
		return _outcome(Code.DUPLICATE, "not interrupted")
	is_interrupted = false
	interrupt_reason = &""
	resumed.emit(phase, day)
	return _outcome(Code.APPLIED)


func to_dict() -> Dictionary:
	return {
		"phase": int(phase),
		"day": day,
		"running": running,
		"interrupted": is_interrupted,
		"reason": String(interrupt_reason),
	}


## Restores a state written by `to_dict`. The input is untrusted; nothing changes
## unless every field is valid.
func restore(data: Dictionary) -> Outcome:
	var problem := _restore_problem(data)
	if not problem.is_empty():
		return _outcome(Code.INVALID_TARGET, problem)
	var raw_reason: Variant = data.get("reason", "")
	var was_running: bool = data["running"]
	var was_interrupted: bool = data["interrupted"]
	phase = (_whole(data["phase"]) as int) as Phase.Id
	day = _whole(data["day"])
	running = was_running
	is_interrupted = was_interrupted
	interrupt_reason = StringName(raw_reason as String)
	serial = 1 if running else 0
	_recent.clear()
	return _outcome(Code.APPLIED)


## Why a saved state cannot be restored, or "".
func _restore_problem(data: Dictionary) -> String:
	if not data.has_all(["phase", "day", "running", "interrupted", "reason"]):
		return "missing fields"
	var raw_day: Variant = _whole(data.get("day"))
	var raw_reason: Variant = data.get("reason", "")
	var problem := ""
	if not Phase.is_valid(_whole(data.get("phase"))):
		problem = "not a phase"
	elif not raw_day is int or raw_day < 0 or raw_day > MAX_DAY:
		problem = "day out of range"
	elif not data.get("running") is bool or not data.get("interrupted") is bool:
		problem = "flags are not booleans"
	elif not raw_reason is String or (raw_reason as String).length() > MAX_REASON_LENGTH:
		problem = "bad interruption reason"
	elif bool(data["interrupted"]) and not bool(data["running"]):
		problem = "interrupted but not running"
	return problem


func _check(target: int, expected_serial: int) -> Outcome:
	var refused := _state_refusal(target, expected_serial)
	if refused != null:
		return refused
	return _edge_refusal(target as Phase.Id)


## A refusal because of the machine's state or the request's serial, or null.
func _state_refusal(target: int, expected_serial: int) -> Outcome:
	if not running:
		return _outcome(Code.NOT_RUNNING, "not running")
	if is_interrupted:
		return _outcome(Code.INTERRUPTED, "interrupted: %s" % interrupt_reason)
	if not Phase.is_valid(target):
		return _outcome(Code.INVALID_TARGET, "not a phase")
	if expected_serial < ANY_SERIAL or expected_serial > serial:
		return _outcome(Code.INVALID_SERIAL, "serial %d is not known" % expected_serial)
	if expected_serial != ANY_SERIAL and expected_serial < serial:
		return _outcome(Code.DUPLICATE, "the game has already moved on")
	return null


## A refusal because the move from the current phase to `to` is not allowed now, or null.
func _edge_refusal(to: Phase.Id) -> Outcome:
	if to == phase:
		return _outcome(Code.DUPLICATE, "already in this phase")
	if not (EDGES[phase] as Array).has(to):
		return _outcome(
			Code.NOT_ALLOWED, "%s cannot follow %s" % [Phase.label(to), Phase.label(phase)]
		)
	if counts_days and phase == Phase.Id.RESULT and day >= MAX_DAY:
		return _outcome(Code.GUARD_FAILED, "day limit reached")
	var context := {"from": phase, "to": to, "day": day}
	for guard: Callable in _guards.get(_edge_key(phase, to), []):
		var reason: String = guard.call(context)
		if not reason.is_empty():
			return _outcome(Code.GUARD_FAILED, reason)
	return null


func _outcome(code: Code, reason: String = "") -> Outcome:
	var out := Outcome.new()
	out.code = code
	out.reason = reason
	out.phase = phase
	out.day = day
	out.serial = serial
	return out


static func _edge_key(from: Phase.Id, to: Phase.Id) -> int:
	return int(from) * 16 + int(to)


## JSON gives whole numbers as floats; accept those, and nothing fractional.
static func _whole(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	return value
