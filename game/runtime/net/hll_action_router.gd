class_name HllActionRouter
extends RefCounted
## The table of client requests the host accepts: for each kind an HllActionSpec and a
## handler. `refusal` runs the whole check chain and returns why a request must not
## reach its handler, or "" when it may. See HllActionSpec for the order of the checks.

const KEY_SEPARATOR: String = ":"

## kind -> HllActionSpec
var _specs: Dictionary = {}
## kind -> Callable
var _handlers: Dictionary = {}
## "pid:kind" -> msec of the last accepted request
var _last_accept: Dictionary = {}


## Registers or replaces a kind. Returns "" or why it was refused.
func register(kind: StringName, spec: HllActionSpec, handler: Callable) -> String:
	if HllNetCodec.kind_text(kind).is_empty():
		return "kind is not lower snake case"
	if not handler.is_valid():
		return "handler is not callable"
	_specs[kind] = spec
	_handlers[kind] = handler
	return ""


func has(kind: StringName) -> bool:
	return _handlers.has(kind)


func handler_of(kind: StringName) -> Callable:
	return _handlers.get(kind, Callable())


## Notes that a player's request of this kind was accepted, for `min_interval_msec`.
func note_accepted(pid: int, kind: StringName, now: int) -> void:
	_last_accept[_key(pid, kind)] = now


func forget(pid: int) -> void:
	for key: String in _last_accept.keys():
		if key.begins_with("%d%s" % [pid, KEY_SEPARATOR]):
			_last_accept.erase(key)


func clear() -> void:
	_last_accept.clear()


## The reason a request must not run, or "". `sender` is the peer id, `pid` the player id,
## `phase` the session phase (-1 when no game runs) and `now` the host clock in msec.
func refusal(
	kind: StringName, payload: Variant, sender: int, pid: int, phase: int, now: int
) -> String:
	var problem := _shape_problem(kind, payload)
	if not problem.is_empty():
		return problem
	var data: Dictionary = payload
	var spec: HllActionSpec = _specs[kind]
	problem = spec.check_payload(data)
	if not problem.is_empty():
		return "bad payload: %s" % problem
	if spec.host_only and sender != HllNet.HOST_ID:
		return "only the host may do this"
	problem = _phase_problem(spec, phase)
	if problem.is_empty():
		problem = _owner_problem(spec, data, pid)
	if problem.is_empty():
		problem = _interval_problem(spec, kind, sender, pid, now)
	return problem


func _shape_problem(kind: StringName, payload: Variant) -> String:
	if kind == &"" or not payload is Dictionary:
		return "malformed request"
	if not has(kind):
		return "unknown action"
	if (payload as Dictionary).size() > HllNet.MAX_PAYLOAD_KEYS:
		return "payload too large"
	if not handler_of(kind).is_valid():
		return "handler unavailable"
	return ""


func _interval_problem(
	spec: HllActionSpec, kind: StringName, sender: int, pid: int, now: int
) -> String:
	if spec.min_interval_msec <= 0 or sender == HllNet.HOST_ID:
		return ""
	var last: int = int(_last_accept.get(_key(pid, kind), -1000000000))
	return "too soon after the last one" if now - last < spec.min_interval_msec else ""


func _phase_problem(spec: HllActionSpec, phase: int) -> String:
	if spec.require_running and phase < 0:
		return "no game is running"
	if not spec.phases.is_empty() and not spec.phases.has(phase):
		return "not allowed in this phase"
	return ""


func _owner_problem(spec: HllActionSpec, data: Dictionary, pid: int) -> String:
	if spec.owner_field.is_empty():
		return ""
	if not data.has(spec.owner_field):
		return "bad payload: %s is missing" % spec.owner_field
	if (
		not spec.owner_check.is_valid()
		or spec.owner_check.call(pid, data[spec.owner_field]) != true
	):
		return "not yours to act for"
	return ""


func _key(pid: int, kind: StringName) -> String:
	return "%d%s%s" % [pid, KEY_SEPARATOR, kind]
